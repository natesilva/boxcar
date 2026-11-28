import ContainerCore
import Foundation

/// A runtime that keeps containers in memory.
actor InMemoryRuntime: ContainerRuntime {
    enum Failure: LocalizedError {
        case containerNotFound(String)

        var errorDescription: String? {
            switch self {
            case .containerNotFound(let id): "Container \(id) not found."
            }
        }
    }

    nonisolated let id: String
    nonisolated let displayName: String

    private let sourceList: [ContainerSource]
    private var containerList: [ContainerInfo]
    private var subscribers: [ContainerSource: [AsyncThrowingStream<Void, any Error>.Continuation]] = [:]

    init(id: String, displayName: String, sources: [ContainerSource], containers: [ContainerInfo]) {
        self.id = id
        self.displayName = displayName
        self.sourceList = sources
        self.containerList = containers
    }

    func sources() async throws -> [ContainerSource] {
        sourceList
    }

    func containers(in source: ContainerSource) async throws -> [ContainerInfo] {
        containerList.filter { $0.ref.source == source }
    }

    func perform(_ action: ContainerAction, on ref: ContainerRef) async throws {
        guard let index = containerList.firstIndex(where: { $0.ref == ref }) else {
            throw Failure.containerNotFound(ref.containerID)
        }
        apply(action, at: index)
        subscribers[ref.source, default: []].forEach { $0.yield() }
    }

    func perform(_ action: ContainerAction, on group: ContainerGroupRef) async throws {
        for index in containerList.indices where containerList[index].groupRef == group {
            apply(action, at: index)
        }
        subscribers[group.source, default: []].forEach { $0.yield() }
    }

    private func apply(_ action: ContainerAction, at index: Int) {
        let container = containerList[index]
        containerList[index] = switch action {
        case .start, .restart: container.with(state: .running, status: "Up 1 second")
        case .stop: container.with(state: .exited, status: "Exited (0) 1 second ago")
        }
    }

    func changes(in source: ContainerSource) async -> AsyncThrowingStream<Void, any Error> {
        let (stream, continuation) = AsyncThrowingStream<Void, any Error>.makeStream()
        subscribers[source, default: []].append(continuation)
        return stream
    }

    func logs(for ref: ContainerRef, after lastLine: String?) async -> AsyncThrowingStream<String, any Error> {
        let lines = (1...3).map { "\(ref.containerID) log line \($0)" }
        let newLines = lastLine.flatMap(lines.firstIndex(of:)).map { Array(lines[($0 + 1)...]) } ?? lines
        return AsyncThrowingStream { continuation in
            newLines.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }

    func subscriberCount(for source: ContainerSource) -> Int {
        subscribers[source, default: []].count
    }
}

extension InMemoryRuntime {
    static func sample() -> InMemoryRuntime {
        let runtimeID = "sample"
        let colima = ContainerSource(runtimeID: runtimeID, name: "colima")
        let vmpal = ContainerSource(runtimeID: runtimeID, name: "vmpal")

        func container(_ source: ContainerSource, _ name: String, _ image: String, _ state: ContainerState, _ status: String) -> ContainerInfo {
            ContainerInfo(ref: ContainerRef(source: source, containerID: name), name: name, image: image, state: state, status: status)
        }

        return InMemoryRuntime(
            id: runtimeID,
            displayName: "Sample",
            sources: [colima, vmpal],
            containers: [
                container(colima, "web", "nginx:latest", .running, "Up 2 hours"),
                container(colima, "db", "postgres:17", .running, "Up 2 hours"),
                container(colima, "worker", "alpine:3", .exited, "Exited (0) 5 minutes ago"),
                container(vmpal, "cache", "redis:7", .paused, "Up 1 hour (Paused)"),
            ]
        )
    }
}

private extension ContainerInfo {
    func with(state: ContainerState, status: String) -> ContainerInfo {
        ContainerInfo(ref: ref, name: name, image: image, state: state, status: status, group: group)
    }
}
