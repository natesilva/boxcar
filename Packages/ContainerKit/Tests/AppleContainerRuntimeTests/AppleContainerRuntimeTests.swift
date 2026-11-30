import AppleContainerRuntime
import CommandExecution
import ContainerCore
import Foundation
import Synchronization
import Testing

struct AppleContainerRuntimeTests {
    private let source = ContainerSource(runtimeID: "apple-container", name: "Apple Container")
    private var ref: ContainerRef { ContainerRef(source: source, containerID: "web") }

    private func makeRuntime(runner: StubRunner, isInstalled: Bool = true) -> AppleContainerRuntime {
        AppleContainerRuntime(
            searchDirectories: [URL(filePath: "/test/bin")],
            isExecutable: { _ in isInstalled },
            runner: runner,
            pollInterval: .milliseconds(1)
        )
    }

    /// The output of container 1.7.1, without the fields that the runtime does not read.
    private static func json(
        id: String,
        state: String = "running",
        created: String = "2026-11-30T05:57:13Z",
        labels: [String: String] = [:],
        ports: String = ""
    ) -> String {
        let labelFields = labels.map { #""\#($0.key)":"\#($0.value)""# }.joined(separator: ",")
        return #"{"configuration":{"creationDate":"\#(created)","id":"\#(id)","image":{"reference":"docker.io/library/alpine:3.22"},"labels":{\#(labelFields)},"publishedPorts":[\#(ports)]},"id":"\#(id)","status":{"networks":[],"state":"\#(state)"}}"#
    }

    private func membership(labels: [String: String]) async throws -> GroupMembership? {
        let runner = StubRunner { _ in "[\(Self.json(id: "shop-db", labels: labels))]" }
        return try await makeRuntime(runner: runner).containers(in: source).first?.group
    }

    @Test(arguments: [(true, ["Apple Container"]), (false, [])])
    func sourcesListOneSourceOnlyWithTheCLI(isInstalled: Bool, names: [String]) async throws {
        let sources = try await makeRuntime(runner: StubRunner { _ in "" }, isInstalled: isInstalled).sources()

        #expect(sources.map(\.name) == names)
    }

    @Test func containersDecodeTheListOutput() async throws {
        let ports = #"{"containerPort":80,"count":2,"hostAddress":"0.0.0.0","hostPort":18080,"proto":"tcp"},{"containerPort":53,"count":1,"hostAddress":"0.0.0.0","hostPort":53,"proto":"udp"}"#
        let runner = StubRunner { _ in "[\(Self.json(id: "web", ports: ports))]" }

        let containers = try await makeRuntime(runner: runner).containers(in: source)

        #expect(runner.arguments == [["list", "--all", "--format", "json"]])
        #expect(containers == [ContainerInfo(
            ref: ref,
            name: "web",
            image: "docker.io/library/alpine:3.22",
            state: .running,
            status: "Running",
            ports: [PublishedPort(hostPort: 18080), PublishedPort(hostPort: 18081)],
            actions: [.start, .stop]
        )])
    }

    @Test(arguments: [("stopped", ContainerState.exited), ("stopping", .running), ("unknown", .unknown)])
    func containersMapTheState(text: String, state: ContainerState) async throws {
        let runner = StubRunner { _ in "[\(Self.json(id: "web", state: text))]" }

        let containers = try await makeRuntime(runner: runner).containers(in: source)

        #expect(containers.map(\.state) == [state])
    }

    @Test func containersListTheNewestFirst() async throws {
        let output = [
            Self.json(id: "old", created: "2026-11-01T00:00:00Z"),
            Self.json(id: "b", created: "2026-11-02T00:00:00Z"),
            Self.json(id: "a", created: "2026-11-02T00:00:00Z"),
        ].joined(separator: ",")

        let containers = try await makeRuntime(runner: StubRunner { _ in "[\(output)]" }).containers(in: source)

        #expect(containers.map(\.name) == ["a", "b", "old"])
    }

    @Test(arguments: [
        ("com.docker.compose.project", "com.docker.compose.service"),
        ("com.compose.project", "com.compose.service"),
        ("com.apple.container.compose.project", "com.apple.container.compose.service"),
        ("mdocker.project", "mdocker.service"),
    ])
    func containersJoinTheProjectOfTheirLabels(projectLabel: String, serviceLabel: String) async throws {
        let group = try await membership(labels: [projectLabel: "shop", serviceLabel: "db"])

        #expect(group == GroupMembership(groupName: "shop", memberName: "db", actions: []))
    }

    @Test(arguments: [
        "com.docker.compose.project",
        "com.compose.project",
        "com.apple.container.compose.project",
        "opossum.project",
        "mdocker.project",
    ])
    func groupMembersWithoutAServiceLabelKeepTheContainerName(projectLabel: String) async throws {
        let group = try await membership(labels: [projectLabel: "shop"])

        #expect(group == GroupMembership(groupName: "shop", memberName: "shop-db", actions: []))
    }

    @Test func containersWithoutAProjectLabelHaveNoGroup() async throws {
        let group = try await membership(labels: ["com.docker.compose.service": "db", "com.example.project": "shop"])

        #expect(group == nil)
    }

    @Test func containersUseTheFirstLabelSet() async throws {
        let group = try await membership(labels: ["com.docker.compose.project": "shop", "mdocker.project": "store"])

        #expect(group?.groupName == "shop")
    }

    @Test func containersIgnoreTheServiceLabelOfAnotherSet() async throws {
        let group = try await membership(labels: ["com.docker.compose.project": "shop", "mdocker.service": "db"])

        #expect(group?.memberName == "shop-db")
    }

    @Test(arguments: [
        (["com.apple.container.compose.project.working-directory": "/Users/test/shop"], "/Users/test/shop"),
        ([:], nil),
    ])
    func containersReportTheFolderLabel(folderLabels: [String: String], folder: String?) async throws {
        let labels = folderLabels.merging(["com.apple.container.compose.project": "shop"]) { first, _ in first }

        let group = try await membership(labels: labels)

        #expect(group?.workingDirectory == folder)
    }

    @Test func containersIgnoreTheFolderLabelOfAnotherSet() async throws {
        let group = try await membership(labels: [
            "com.docker.compose.project": "shop",
            "com.docker.compose.project.working_dir": "/Users/test/shop",
            "com.apple.container.compose.project.working-directory": "/Users/test/shop",
        ])

        #expect(group != nil)
        #expect(group?.workingDirectory == nil)
    }

    @Test func containersRejectAnotherOutputFormat() async {
        let runner = StubRunner { _ in #"[{"status":"running"}]"# }

        await #expect(throws: AppleContainerError.unsupportedCLI) {
            try await makeRuntime(runner: runner).containers(in: source)
        }
    }

    @Test func containersReportAStoppedService() async {
        let runner = StubRunner { _ in throw CommandError.failed(message: "XPC connection error") }

        await #expect(throws: AppleContainerError.serviceNotRunning) {
            try await makeRuntime(runner: runner).containers(in: source)
        }
        #expect(runner.arguments.last == ["system", "status"])
    }

    @Test func containersKeepTheErrorWhileTheServiceRuns() async {
        let runner = StubRunner { arguments in
            if arguments.first == "list" {
                throw CommandError.timedOut
            }
            return ""
        }

        await #expect(throws: CommandError.timedOut) {
            try await makeRuntime(runner: runner).containers(in: source)
        }
    }

    @Test(arguments: [(ContainerAction.start, "start"), (.stop, "stop")])
    func performRunsMatchingCommand(action: ContainerAction, command: String) async throws {
        let runner = StubRunner { _ in "" }

        try await makeRuntime(runner: runner).perform(action, on: ref)

        #expect(runner.arguments == [[command, "web"]])
    }

    /// A stop deletes a container that was run with `--rm`, so a restart must not stop it.
    @Test func restartRunsNoCommand() async {
        let runner = StubRunner { _ in "" }

        await #expect(throws: CocoaError.self) {
            try await makeRuntime(runner: runner).perform(.restart, on: ref)
        }
        #expect(runner.arguments.isEmpty)
    }

    @Test(arguments: ContainerAction.allCases)
    func groupActionRunsNoCommand(action: ContainerAction) async {
        let runner = StubRunner { _ in "" }

        await #expect(throws: CocoaError.self) {
            try await makeRuntime(runner: runner).perform(action, on: ContainerGroupRef(source: source, name: "shop"))
        }
        #expect(runner.arguments.isEmpty)
    }

    @Test func changesYieldOnlyForADifferentListAndFailWithTheList() async {
        let states = Mutex(["running", "running", "stopped", "stopped"])
        let runner = StubRunner { arguments in
            guard arguments.first == "list" else {
                return ""
            }
            guard let state = states.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else {
                throw CommandError.timedOut
            }
            return "[\(Self.json(id: "web", state: state))]"
        }

        var count = 0
        await #expect(throws: CommandError.timedOut) {
            for try await _ in await makeRuntime(runner: runner).changes(in: source) {
                count += 1
            }
        }

        #expect(count == 2)
    }

    @Test func logsFollowTheTail() async throws {
        let runner = StubRunner { _ in "one\ntwo" }

        var lines: [String] = []
        for try await line in await makeRuntime(runner: runner).logs(for: ref) {
            lines.append(line)
        }

        #expect(runner.arguments == [["logs", "--follow", "-n", "500", "web"]])
        #expect(lines == ["one", "two"])
    }
}

private final class StubRunner: CommandRunner {
    private let respond: @Sendable ([String]) throws -> String
    private let recorded = Mutex<[[String]]>([])

    init(respond: @escaping @Sendable ([String]) throws -> String) {
        self.respond = respond
    }

    var arguments: [[String]] {
        recorded.withLock { $0 }
    }

    func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> String {
        recorded.withLock { $0.append(arguments) }
        return try respond(arguments)
    }

    func lines(_ executable: URL, arguments: [String], includeStandardError: Bool) -> AsyncThrowingStream<String, any Error> {
        recorded.withLock { $0.append(arguments) }
        let output = Result { try respond(arguments) }
        return AsyncThrowingStream { continuation in
            switch output {
            case .success(let text):
                text.split(whereSeparator: \.isNewline).forEach { continuation.yield(String($0)) }
                continuation.finish()
            case .failure(let error):
                continuation.finish(throwing: error)
            }
        }
    }

    func terminateRunningProcesses() {}
}
