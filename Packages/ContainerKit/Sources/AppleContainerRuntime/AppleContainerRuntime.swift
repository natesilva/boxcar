import CommandExecution
import ContainerCore
import Foundation

public enum AppleContainerError: LocalizedError, Equatable {
    case cliNotFound
    case unsupportedCLI
    case serviceNotRunning

    public var errorDescription: String? {
        switch self {
        case .cliNotFound: String(localized: "The container CLI was not found.", bundle: #bundle, comment: "Error shown when the app cannot find the container executable.")
        case .unsupportedCLI: String(localized: "This version of the container command is not supported.", bundle: #bundle, comment: "Error shown when the app cannot read the output of the container command.")
        case .serviceNotRunning: String(localized: "Not running", bundle: #bundle, comment: "Error shown under Apple Container when its service does not run.")
        }
    }
}

/// Lists and controls the containers of Apple Container through the `container` CLI.
public struct AppleContainerRuntime: ContainerRuntime {
    public let id = "apple-container"
    public let displayName = "Apple Container"

    /// The directories where Homebrew and Apple's installer package put the CLI. The
    /// runtime does not search `PATH`, because `container` is a common name for a command.
    public static let defaultSearchDirectories = ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(filePath: $0) }

    private let searchDirectories: [URL]
    private let isExecutable: @Sendable (URL) -> Bool
    private let runner: any CommandRunner
    private let pollInterval: Duration

    private static let listTimeout: Duration = .seconds(15)
    private static let actionTimeout: Duration = .seconds(60)
    static let logTailLines = 500

    public init(
        searchDirectories: [URL] = AppleContainerRuntime.defaultSearchDirectories,
        isExecutable: @escaping @Sendable (URL) -> Bool = { FileManager.default.isExecutableFile(atPath: $0.path) },
        runner: any CommandRunner = SubprocessCommandRunner(),
        pollInterval: Duration = .seconds(5)
    ) {
        self.searchDirectories = searchDirectories
        self.isExecutable = isExecutable
        self.runner = runner
        self.pollInterval = pollInterval
    }

    public var isInstalled: Bool { locate() != nil }

    public func sources() async throws -> [ContainerSource] {
        isInstalled ? [ContainerSource(runtimeID: id, name: displayName)] : []
    }

    public func containers(in source: ContainerSource) async throws -> [ContainerInfo] {
        let output: String
        do {
            output = try await container(["list", "--all", "--format", "json"], timeout: Self.listTimeout)
        } catch let error as CommandError {
            throw await isServiceRunning() ? error : AppleContainerError.serviceNotRunning
        }
        do {
            return try AppleContainerOutput.containers(from: output).map { $0.containerInfo(in: source) }
        } catch is DecodingError {
            throw AppleContainerError.unsupportedCLI
        }
    }

    /// The CLI has no `restart` command. A stop and then a start is not a safe replacement,
    /// because the stop deletes a container that was run with `--rm`, and the CLI does not
    /// report which containers those are.
    public func perform(_ action: ContainerAction, on ref: ContainerRef) async throws {
        let command = switch action {
        case .start: "start"
        case .stop: "stop"
        case .restart: throw CocoaError(.featureUnsupported)
        }
        _ = try await container([command, ref.containerID], timeout: Self.actionTimeout)
    }

    /// Apple Container cannot control a project as a whole, so the runtime reports
    /// no group actions.
    public func perform(_ action: ContainerAction, on group: ContainerGroupRef) async throws {
        throw CocoaError(.featureUnsupported)
    }

    /// The CLI cannot report events, so the stream lists the containers at intervals and
    /// yields when the list differs. It also yields for the first list, because a container
    /// can change after the caller's own list and before the first list of the stream.
    public func changes(in source: ContainerSource) async -> AsyncThrowingStream<Void, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var previous: [ContainerInfo]?
                do {
                    while true {
                        let current = try await containers(in: source)
                        if current != previous {
                            continuation.yield()
                        }
                        previous = current
                        try await Task.sleep(for: pollInterval)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// `container logs --follow` continues when the container stops and starts again,
    /// so the stream does not end by itself.
    public func logs(for ref: ContainerRef, after lastLine: String?) async -> AsyncThrowingStream<String, any Error> {
        guard let executable = locate() else {
            return AsyncThrowingStream { $0.finish(throwing: AppleContainerError.cliNotFound) }
        }
        // shortcut: the CLI cannot add timestamps to log lines, so a new stream ignores
        // `lastLine` and repeats the tail. Use the timestamps when the CLI has them.
        return runner.lines(executable, arguments: ["logs", "--follow", "-n", String(Self.logTailLines), ref.containerID])
    }

    public func shutdown() {
        runner.terminateRunningProcesses()
    }

    /// `container system status` fails if the service does not run or does not respond.
    private func isServiceRunning() async -> Bool {
        (try? await container(["system", "status"], timeout: Self.listTimeout)) != nil
    }

    private func locate() -> URL? {
        searchDirectories.lazy.map { $0.appending(path: "container") }.first(where: isExecutable)
    }

    private func container(_ arguments: [String], timeout: Duration) async throws -> String {
        guard let executable = locate() else {
            throw AppleContainerError.cliNotFound
        }
        return try await runner.run(executable, arguments: arguments, timeout: timeout)
    }
}
