import ContainerCore
import Foundation
import OSLog

/// Decodes the output of `docker … --format json`, which prints one JSON object per line.
enum DockerOutput {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Boxcar", category: "DockerOutput")

    struct Context: Decodable, Equatable {
        let name: String
        let endpoint: String?

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case endpoint = "DockerEndpoint"
        }

        /// The socket path of a `unix://` endpoint. Other endpoint types have no local path.
        var socketPath: String? {
            guard let endpoint, let url = URL(string: endpoint), url.scheme == "unix" else {
                return nil
            }
            return url.path
        }

        private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "0.0.0.0"]

        /// The host of an `ssh://` or `tcp://` endpoint on another machine. An SSH host can
        /// be an alias from the SSH configuration, which only SSH can resolve.
        var remoteHost: String? {
            guard let endpoint, let url = URL(string: endpoint),
                  let scheme = url.scheme?.lowercased(), scheme == "ssh" || scheme == "tcp",
                  let host = url.host(percentEncoded: false), !Self.loopbackHosts.contains(host.lowercased())
            else {
                return nil
            }
            return host
        }
    }

    struct Container: Decodable, Equatable {
        let id: String
        let names: String
        let image: String
        let state: String
        let status: String
        let labels: String?
        let ports: String?

        enum CodingKeys: String, CodingKey {
            case id = "ID"
            case names = "Names"
            case image = "Image"
            case state = "State"
            case status = "Status"
            case labels = "Labels"
            case ports = "Ports"
        }

        /// `Labels` is one comma-separated string of `key=value` pairs. Some values, such
        /// as Compose's `config_files` and directory paths, can contain commas, so splitting
        /// on commas is reliable only for labels whose values cannot contain them. Compose
        /// project and service names cannot. Read other labels from `docker inspect`.
        func label(_ key: String) -> String? {
            let prefix = "\(key)="
            return labels?
                .split(separator: ",")
                .first { $0.hasPrefix(prefix) }
                .map { String($0.dropFirst(prefix.count)) }
        }

        func composeMembership(workingDirectory: String?) -> GroupMembership? {
            guard let project = label("com.docker.compose.project") else {
                return nil
            }
            return GroupMembership(
                groupName: project,
                memberName: label("com.docker.compose.service") ?? primaryName,
                workingDirectory: workingDirectory
            )
        }

        /// The host addresses of a published port that `localhost` reaches on the Mac.
        private static let localhostAddresses: Set<String> = ["0.0.0.0", "::", "127.0.0.1", "::1"]

        /// `Ports` is a comma-separated list of mappings, such as `0.0.0.0:5173->5173/tcp, [::]:5173->5173/tcp`.
        /// Engines list a port once for each host address, and a range as `8000-8002->8000-8002/tcp`.
        /// Ports that are exposed but not published have no `->`. The browser can open only TCP ports.
        /// A remote machine does not accept connections from the Mac on its loopback addresses.
        /// A local port that `localhost` does not reach keeps its own address.
        func publishedPorts(remoteHost: String? = nil) -> [PublishedPort] {
            let mappedPorts = (ports ?? "").split(separator: ",").flatMap { entry -> [(Int, String)] in
                let mapping = entry.trimmingCharacters(in: .whitespaces)
                guard mapping.hasSuffix("/tcp"),
                      let arrow = mapping.range(of: "->"),
                      remoteHost == nil || !Self.isLoopbackMapping(mapping),
                      let colon = mapping[..<arrow.lowerBound].lastIndex(of: ":")
                else {
                    return []
                }
                let address = mapping[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                let host = remoteHost ?? (Self.localhostAddresses.contains(address) ? "localhost" : address)
                let portText = mapping[mapping.index(after: colon)..<arrow.lowerBound]
                let bounds = portText.split(separator: "-").compactMap { Int($0) }
                switch bounds.count {
                case 1: return [(bounds[0], host)]
                case 2 where bounds[0] <= bounds[1]: return (bounds[0]...bounds[1]).map { ($0, host) }
                default: return []
                }
            }
            let hostsByPort = Dictionary(mappedPorts) { first, second in second == "localhost" ? second : first }
            return hostsByPort.sorted { $0.key < $1.key }.map { PublishedPort(hostPort: $0.key, host: $0.value) }
        }

        private static func isLoopbackMapping(_ mapping: String) -> Bool {
            ["127.", "::1:", "[::1]:"].contains { mapping.hasPrefix($0) }
        }

        /// `Names` is a comma-separated list. The first name is the container's own name.
        var primaryName: String {
            names.split(separator: ",").first.map(String.init) ?? id
        }
    }

    /// One element of the JSON array that `docker inspect --type container` prints.
    struct Inspection: Decodable, Equatable {
        let id: String
        let state: State
        let config: Config?

        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case state = "State"
            case config = "Config"
        }

        struct Config: Decodable, Equatable {
            let labels: [String: String]?

            enum CodingKeys: String, CodingKey {
                case labels = "Labels"
            }
        }

        var workingDirectory: String? {
            config?.labels?["com.docker.compose.project.working_dir"]
        }

        struct State: Decodable, Equatable {
            let exitCode: Int
            let oomKilled: Bool
            let health: Health?

            enum CodingKeys: String, CodingKey {
                case exitCode = "ExitCode"
                case oomKilled = "OOMKilled"
                case health = "Health"
            }
        }

        struct Health: Decodable, Equatable {
            let status: String

            enum CodingKeys: String, CodingKey {
                case status = "Status"
            }
        }

        var diagnostics: ContainerDiagnostics {
            ContainerDiagnostics(
                health: state.health.flatMap { HealthStatus(rawValue: $0.status) },
                exitCode: state.exitCode,
                outOfMemory: state.oomKilled
            )
        }
    }

    static func contexts(from output: String) throws -> [Context] {
        try decodeLines(output)
    }

    static func containers(from output: String) throws -> [Container] {
        try decodeLines(output)
    }

    /// Returns the inspection of each inspected container, keyed by container ID.
    static func inspections(from output: String) throws -> [String: Inspection] {
        let inspections = try JSONDecoder().decode([Inspection].self, from: Data(output.utf8))
        return Dictionary(inspections.map { ($0.id, $0) }) { first, _ in first }
    }

    /// Skips a line that does not decode, so that one unexpected line does not hide a whole
    /// context. Throws if no line decodes, because the output then has an unknown format.
    private static func decodeLines<T: Decodable>(_ output: String) throws -> [T] {
        let decoder = JSONDecoder()
        var values: [T] = []
        var failures: [any Error] = []
        for line in output.split(whereSeparator: \.isNewline) where !line.allSatisfy(\.isWhitespace) {
            do {
                values.append(try decoder.decode(T.self, from: Data(line.utf8)))
            } catch {
                failures.append(error)
            }
        }
        if values.isEmpty, let failure = failures.first {
            throw failure
        }
        for failure in failures {
            logger.error("Skipped a line of docker output: \(String(describing: failure), privacy: .public)")
        }
        return values
    }
}

extension DockerOutput.Container {
    func containerInfo(in source: ContainerSource, inspection: DockerOutput.Inspection? = nil) -> ContainerInfo {
        ContainerInfo(
            ref: ContainerRef(source: source, containerID: id),
            name: primaryName,
            image: image,
            state: ContainerState(rawValue: state) ?? .unknown,
            status: status,
            group: composeMembership(workingDirectory: inspection?.workingDirectory),
            diagnostics: inspection?.diagnostics ?? ContainerDiagnostics(),
            ports: publishedPorts(remoteHost: source.remoteHost)
        )
    }
}
