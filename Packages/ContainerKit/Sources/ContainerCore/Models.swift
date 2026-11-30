import Foundation

public enum ContainerState: String, Sendable, Codable {
    case created
    case running
    case paused
    case restarting
    case removing
    case exited
    case dead
    case unknown

    public var isActive: Bool {
        switch self {
        case .running, .paused, .restarting: true
        case .created, .removing, .exited, .dead, .unknown: false
        }
    }

    public func allows(_ action: ContainerAction) -> Bool {
        switch action {
        case .start: !isActive
        case .stop, .restart: isActive
        }
    }
}

public enum ContainerAction: Sendable, CaseIterable {
    case start
    case stop
    case restart
}

/// A place that containers come from, such as one Docker context.
public struct ContainerSource: Identifiable, Hashable, Sendable, Codable {
    public let runtimeID: String
    public let name: String
    /// The name that the app shows to a person.
    public let displayName: String
    /// The host name of the engine, if the engine runs on another machine.
    public let remoteHost: String?

    public var id: String { "\(runtimeID)/\(name)" }

    public init(runtimeID: String, name: String, displayName: String? = nil, remoteHost: String? = nil) {
        self.runtimeID = runtimeID
        self.name = name
        self.displayName = displayName ?? name
        self.remoteHost = remoteHost
    }
}

public struct ContainerRef: Hashable, Sendable, Codable {
    public let source: ContainerSource
    public let containerID: String

    public init(source: ContainerSource, containerID: String) {
        self.source = source
        self.containerID = containerID
    }
}

/// A named set of containers, such as a Compose project. Some runtimes can control a group as a whole.
public struct ContainerGroupRef: Hashable, Sendable {
    public let source: ContainerSource
    public let name: String

    public init(source: ContainerSource, name: String) {
        self.source = source
        self.name = name
    }
}

public struct GroupMembership: Hashable, Sendable {
    public let groupName: String
    /// The container's name inside the group, such as a Compose service name.
    public let memberName: String
    /// The path of the directory that holds the group's definition, such as a Compose file.
    public let workingDirectory: String?
    /// The actions that the runtime can perform on the whole group.
    public let actions: [ContainerAction]

    public init(
        groupName: String,
        memberName: String,
        workingDirectory: String? = nil,
        actions: [ContainerAction] = ContainerAction.allCases
    ) {
        self.groupName = groupName
        self.memberName = memberName
        self.workingDirectory = workingDirectory
        self.actions = actions
    }
}

/// A TCP port of a container that the engine publishes on the host.
public struct PublishedPort: Identifiable, Hashable, Sendable {
    public let host: String
    public let hostPort: Int

    public var id: Int { hostPort }

    /// The address that reaches the port from the Mac, as a person types it.
    public var address: String {
        host.contains(":") ? "[\(host)]:\(hostPort)" : "\(host):\(hostPort)"
    }

    public var url: URL? { URL(string: "http://\(address)") }

    public init(hostPort: Int, host: String = "localhost") {
        self.hostPort = hostPort
        self.host = host
    }

    /// The host addresses of a published port that `localhost` reaches on the Mac.
    private static let localhostAddresses: Set<String> = ["0.0.0.0", "::", "127.0.0.1", "::1"]

    /// The host name or address that reaches a port that listens on `address` on this Mac.
    public static func localHost(listeningOn address: String) -> String {
        localhostAddresses.contains(address) ? "localhost" : address
    }

    /// Returns one port for each port number, in ascending order. An engine can publish a
    /// port on several host addresses, and then `localhost` is preferred.
    public static func unique(_ ports: [PublishedPort]) -> [PublishedPort] {
        Dictionary(ports.map { ($0.hostPort, $0) }) { first, second in second.host == "localhost" ? second : first }
            .values
            .sorted { $0.hostPort < $1.hostPort }
    }
}

public enum HealthStatus: String, Sendable, Codable {
    case starting
    case healthy
    case unhealthy
}

/// Details that explain a container's state. A runtime sets the details that it can find.
public struct ContainerDiagnostics: Hashable, Sendable {
    public let health: HealthStatus?
    /// The exit code of the container's last run.
    public let exitCode: Int?
    /// Whether the kernel stopped the container's last run because it used too much memory.
    public let outOfMemory: Bool

    public init(health: HealthStatus? = nil, exitCode: Int? = nil, outOfMemory: Bool = false) {
        self.health = health
        self.exitCode = exitCode
        self.outOfMemory = outOfMemory
    }
}

/// How well a container works, from normal operation to a failure.
public enum ContainerCondition: Sendable, CaseIterable {
    case normal
    case warning
    case critical
    case inactive
}

public struct ContainerInfo: Identifiable, Hashable, Sendable {
    public let ref: ContainerRef
    public let name: String
    public let image: String
    public let state: ContainerState
    public let status: String
    public let group: GroupMembership?
    public let diagnostics: ContainerDiagnostics
    public let ports: [PublishedPort]
    /// The actions that the runtime can perform on the container.
    public let actions: [ContainerAction]

    public var id: ContainerRef { ref }

    /// The name inside the container's group, or the container's own name if it has no group.
    public var memberName: String {
        group?.memberName ?? name
    }

    public var groupRef: ContainerGroupRef? {
        group.map { ContainerGroupRef(source: ref.source, name: $0.groupName) }
    }

    public init(
        ref: ContainerRef,
        name: String,
        image: String,
        state: ContainerState,
        status: String,
        group: GroupMembership? = nil,
        diagnostics: ContainerDiagnostics = ContainerDiagnostics(),
        ports: [PublishedPort] = [],
        actions: [ContainerAction] = ContainerAction.allCases
    ) {
        self.ref = ref
        self.name = name
        self.image = image
        self.state = state
        self.status = status
        self.group = group
        self.diagnostics = diagnostics
        self.ports = ports
        self.actions = actions
    }

    /// A container in the `restarting` state is in a restart loop after repeated failures.
    public var condition: ContainerCondition {
        switch state {
        case .dead, .restarting: .critical
        case .running: diagnostics.health == .unhealthy ? .warning : .normal
        case .paused: .warning
        case .exited: exitCondition
        case .created, .removing, .unknown: .inactive
        }
    }

    /// A process that stops because of a signal exits with code 128 plus the signal number.
    /// `docker stop` sends SIGTERM (143), or SIGINT (130) if the image sets it as its stop signal.
    /// It sends SIGKILL (137) if the container does not stop within the timeout.
    private static let normalStopExitCodes: Set<Int> = [0, 130, 137, 143]

    private var exitCondition: ContainerCondition {
        if diagnostics.outOfMemory {
            return .critical
        }
        if let exitCode = diagnostics.exitCode, !Self.normalStopExitCodes.contains(exitCode) {
            return .warning
        }
        return .inactive
    }
}
