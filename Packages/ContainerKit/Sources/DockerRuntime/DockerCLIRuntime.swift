import CommandExecution
import ContainerCore
import Foundation

public enum DockerError: LocalizedError, HelpLinkedError, Equatable {
    case cliNotFound
    case unsupportedCLI
    case composeNotFound
    case engineNotRunning
    case cannotConnect(host: String, details: String)

    /// The page with instructions to install the docker CLI.
    public var helpURL: URL? {
        self == .cliNotFound ? URL(string: "https://github.com/natesilva/boxcar/blob/main/docs/install-docker.md") : nil
    }

    public var failureReason: String? {
        switch self {
        case .cannotConnect(_, let details): details
        case .cliNotFound, .unsupportedCLI, .composeNotFound, .engineNotRunning: nil
        }
    }

    public var errorDescription: String? {
        switch self {
        case .cliNotFound: String(localized: "The docker CLI was not found.", bundle: #bundle, comment: "Error shown when the app cannot find the docker executable.")
        case .unsupportedCLI: String(localized: "A Docker CLI is required. The current command is not supported.", bundle: #bundle, comment: "Error shown when the docker command does not list its contexts in the Docker CLI's format, for example because it is Podman.")
        case .composeNotFound: String(localized: "Docker Compose was not found.", bundle: #bundle, comment: "Error shown when an action on a Compose project fails because neither the Compose plugin nor docker-compose is installed.")
        case .engineNotRunning: String(localized: "Not running", bundle: #bundle, comment: "Error shown under a Docker context whose engine does not accept connections, for example because its app was quit.")
        case .cannotConnect(let host, _): String(localized: "Cannot connect to \(host)", bundle: #bundle, comment: "Error shown under a Docker context on another machine when the app cannot connect to it. The value is the host name.")
        }
    }

    private static let unreachableMarkers = ["failed to connect to the docker api", "cannot connect to the docker daemon"]

    /// The docker CLI reports an unreachable engine with a long message that contains the socket path.
    static func isEngineUnreachable(_ error: any Error) -> Bool {
        guard case CommandError.failed(let message) = error else {
            return false
        }
        let lowercased = message.lowercased()
        return unreachableMarkers.contains { lowercased.contains($0) }
    }

    /// The error for a failed connection to a remote host, or `nil` if the error has another
    /// cause. A response of the engine shows that the connection works.
    static func connectionFailure(_ error: any Error, host: String) -> DockerError? {
        switch error {
        case CommandError.failed(let message) where !message.hasPrefix("Error response from daemon"):
            .cannotConnect(host: host, details: message)
        case CommandError.timedOut:
            .cannotConnect(host: host, details: error.localizedDescription)
        default:
            nil
        }
    }
}

/// Lists and controls containers in every Docker context through the `docker` CLI.
public struct DockerCLIRuntime: ContainerRuntime {
    public let id = "docker"
    public let displayName = "Docker"

    private let locator: DockerCLILocator
    private let runner: any CommandRunner
    private let now: @Sendable () -> Date
    private let eventProcessTimeout: Duration
    /// Reports whether anything exists at a path. The default reads the attributes of a symlink
    /// itself, so a symlink with a missing target counts as existing.
    private let entryExists: @Sendable (String) -> Bool
    /// Whether `sources()` fails if the docker CLI is not installed. If the app has another
    /// engine, a person does not need the CLI, and the error would only be noise.
    private let reportsMissingCLI: @Sendable () -> Bool

    private static let listTimeout: Duration = .seconds(15)
    /// `docker stop` waits up to 10 seconds before it kills the container, so actions need a longer timeout.
    private static let actionTimeout: Duration = .seconds(60)
    /// Compose stops a project's containers in dependency order, so a project takes longer than one container.
    private static let groupActionTimeout: Duration = .seconds(180)

    public init(
        locator: DockerCLILocator = DockerCLILocator(),
        runner: any CommandRunner = SubprocessCommandRunner(),
        now: @escaping @Sendable () -> Date = { Date() },
        eventProcessTimeout: Duration? = nil,
        entryExists: @escaping @Sendable (String) -> Bool = { (try? FileManager.default.attributesOfItem(atPath: $0)) != nil },
        reportsMissingCLI: @escaping @Sendable () -> Bool = { true }
    ) {
        self.locator = locator
        self.runner = runner
        self.now = now
        self.eventProcessTimeout = eventProcessTimeout ?? .seconds(Self.eventWindowSeconds + 30)
        self.entryExists = entryExists
        self.reportsMissingCLI = reportsMissingCLI
    }

    public func sources() async throws -> [ContainerSource] {
        if locator.locate() == nil && !reportsMissingCLI() {
            return []
        }
        let output = try await docker(["context", "ls", "--format", "json"], timeout: Self.listTimeout)
        let contexts: [DockerOutput.Context]
        do {
            contexts = try DockerOutput.contexts(from: output)
        } catch is DecodingError {
            throw DockerError.unsupportedCLI
        }
        let uniqueContexts = DockerOutput.uniqueContexts(contexts, resolveSymlinks: DockerOutput.resolveSymlinks)
        return DockerOutput.removingUnusedDefaultContext(uniqueContexts, entryExists: entryExists)
            .map { ContainerSource(runtimeID: id, name: $0.name, displayName: $0.displayName, remoteHost: $0.remoteHost) }
    }

    public func containers(in source: ContainerSource) async throws -> [ContainerInfo] {
        let output: String
        do {
            output = try await docker(
                ["--context", source.name, "ps", "--all", "--no-trunc", "--format", "json"],
                timeout: Self.listTimeout
            )
        } catch {
            if let host = source.remoteHost, let failure = DockerError.connectionFailure(error, host: host) {
                throw failure
            }
            if DockerError.isEngineUnreachable(error) {
                throw DockerError.engineNotRunning
            }
            throw error
        }
        let containers = try DockerOutput.containers(from: output)
        let inspections = await inspections(of: containers.map(\.id), in: source)
        return containers.map { $0.containerInfo(in: source, inspection: inspections[$0.id]) }
    }

    /// `docker inspect` fails if a container was removed after `docker ps` listed it.
    /// The removal also causes a change event, and the next refresh gets the inspections.
    /// Until then, the containers are shown without diagnostics and working directories.
    private func inspections(of containerIDs: [String], in source: ContainerSource) async -> [String: DockerOutput.Inspection] {
        guard !containerIDs.isEmpty else {
            return [:]
        }
        do {
            let output = try await docker(
                ["--context", source.name, "inspect", "--type", "container"] + containerIDs,
                timeout: Self.listTimeout
            )
            return try DockerOutput.inspections(from: output)
        } catch {
            return [:]
        }
    }

    public func perform(_ action: ContainerAction, on ref: ContainerRef) async throws {
        _ = try await docker(
            ["--context", ref.source.name, action.dockerCommand, ref.containerID],
            timeout: Self.actionTimeout
        )
    }

    /// Compose finds a project's containers by their labels, so the compose file is not needed.
    /// Compose also starts and stops the services in the order of their `depends_on` settings.
    /// Compose writes progress to standard error. `--progress quiet` removes it, so that
    /// the first line of standard error describes the failure.
    public func perform(_ action: ContainerAction, on group: ContainerGroupRef) async throws {
        let compose = try await composeCommand()
        _ = try await runner.run(
            compose.executable,
            arguments: ["--context", group.source.name] + compose.subcommand
                + ["--progress", "quiet", "--project-name", group.name, action.dockerCommand],
            timeout: Self.groupActionTimeout
        )
    }

    /// Prefers the `docker compose` plugin. Homebrew's `docker-compose` is not a plugin
    /// until the user changes the Docker configuration, so the runtime can also run it directly.
    private func composeCommand() async throws -> (executable: URL, subcommand: [String]) {
        guard let docker = locator.locate() else {
            throw DockerError.cliNotFound
        }
        do {
            _ = try await runner.run(docker, arguments: ["compose", "version"], timeout: Self.listTimeout)
            return (docker, ["compose"])
        } catch CommandError.failed {
            guard let standalone = locator.locateStandaloneCompose() else {
                throw DockerError.composeNotFound
            }
            return (standalone, [])
        }
    }

    /// Health checks create frequent `exec_*` events, so the runtime does not ask for them.
    /// Docker sends a `health_status` event only when the health status changes.
    static let watchedEvents = ["create", "destroy", "start", "stop", "die", "restart", "pause", "unpause", "rename", "health_status"]

    /// `docker events` runs in back-to-back windows of this length. Each process
    /// exits by itself at the end of its window, so no process stays behind
    /// for long after the app quits or crashes. Each window starts where the
    /// previous one ended, so no events are lost between windows. If a whole
    /// window is already in the past, for example after the Mac slept, the runtime
    /// skips to the current time and yields one change in place of the skipped events.
    static let eventWindowSeconds = 60

    /// A process can exit before its window ends. This interval prevents a tight loop of processes.
    static let minimumEventWindowInterval: Duration = .seconds(1)

    public func changes(in source: ContainerSource) async -> AsyncThrowingStream<Void, any Error> {
        guard let executable = locator.locate() else {
            return AsyncThrowingStream { $0.finish(throwing: DockerError.cliNotFound) }
        }
        let filters = ["type=container"] + Self.watchedEvents.map { "event=\($0)" }
        let baseArguments = ["--context", source.name, "events", "--format", "{{.Action}}"]
            + filters.flatMap { ["--filter", $0] }

        return AsyncThrowingStream { [runner, now, eventProcessTimeout] continuation in
            let task = Task {
                var since = Int(now().timeIntervalSince1970)
                do {
                    while !Task.isCancelled {
                        let current = Int(now().timeIntervalSince1970)
                        if since + Self.eventWindowSeconds < current {
                            since = current
                            continuation.yield()
                        }
                        let until = since + Self.eventWindowSeconds
                        let arguments = baseArguments + ["--since", String(since), "--until", String(until)]
                        let earliestNextStart = ContinuousClock.now + Self.minimumEventWindowInterval
                        try await Self.withTimeout(eventProcessTimeout) {
                            for try await _ in runner.lines(executable, arguments: arguments) {
                                continuation.yield()
                            }
                        }
                        since = until
                        try await Task.sleep(until: earliestNextStart, clock: .continuous)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A `docker events` process can stay after the end of its window, for example when the
    /// engine does not respond or the network connection is lost. Cancellation stops the process.
    /// The timeout does not count the time that the Mac sleeps.
    private static func withTimeout(_ timeout: Duration, _ operation: @escaping @Sendable () async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask(operation: operation)
            group.addTask {
                try await Task.sleep(for: timeout, clock: .suspending)
                throw CommandError.timedOut
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    static let logTailLines = 500
    /// A resumed stream asks for as many lines as the log window keeps, so that the lines
    /// at the start of a new run are not cut off.
    static let resumedLogTailLines = 10_000

    /// `docker logs --since` includes lines with exactly the given timestamp, so the
    /// stream drops its first line if that line is the last line of the earlier stream.
    /// The timestamp is the first word of the line, because the runtime asks for `--timestamps`.
    /// A line without a timestamp is a message of the docker CLI, not a log line. The stream
    /// does not yield it. If the command fails, the error message is the last such message
    /// that is not blank and that no log line follows.
    /// The runtime does not compare the timestamp with the clock of the Mac, because the
    /// clock of a container VM can differ from it.
    public func logs(for ref: ContainerRef, after lastLine: String?) async -> AsyncThrowingStream<String, any Error> {
        guard let executable = locator.locate() else {
            return AsyncThrowingStream { $0.finish(throwing: DockerError.cliNotFound) }
        }
        let since = lastLine?.split(separator: " ", maxSplits: 1).first.map(String.init)
        let sinceArguments = since.map { ["--since", $0] } ?? []
        let tailLines = since == nil ? Self.logTailLines : Self.resumedLogTailLines
        // `docker logs` writes the container's standard error to its own standard error.
        let lines = runner.lines(
            executable,
            arguments: ["--context", ref.source.name, "logs", "--follow", "--timestamps"] + sinceArguments + ["--tail", String(tailLines), ref.containerID],
            includeStandardError: true
        )
        return AsyncThrowingStream { continuation in
            let task = Task {
                var cliMessage: String?
                // Building a regex is slow, so the stream builds it one time and not for each line.
                let timestamp = /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})/
                do {
                    var isFirstLine = true
                    for try await line in lines {
                        guard line.prefixMatch(of: timestamp) != nil else {
                            if !line.allSatisfy(\.isWhitespace) {
                                cliMessage = line
                            }
                            continue
                        }
                        cliMessage = nil
                        defer { isFirstLine = false }
                        if isFirstLine && line == lastLine {
                            continue
                        }
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch CommandError.failed(let message) {
                    continuation.finish(throwing: CommandError.failed(message: cliMessage ?? message))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func shutdown() {
        runner.terminateRunningProcesses()
    }

    private func docker(_ arguments: [String], timeout: Duration) async throws -> String {
        guard let executable = locator.locate() else {
            throw DockerError.cliNotFound
        }
        return try await runner.run(executable, arguments: arguments, timeout: timeout)
    }
}

extension ContainerAction {
    var dockerCommand: String {
        switch self {
        case .start: "start"
        case .stop: "stop"
        case .restart: "restart"
        }
    }
}
