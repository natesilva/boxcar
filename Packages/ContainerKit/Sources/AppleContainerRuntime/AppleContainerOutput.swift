import ContainerCore
import Foundation

enum AppleContainerOutput {
    /// One element of the JSON array that `container list --format json` prints.
    struct Container: Decodable {
        let id: String
        let configuration: Configuration
        let status: Status

        struct Configuration: Decodable {
            let creationDate: String
            let image: Image
            let labels: [String: String]
            let publishedPorts: [Port]
        }

        struct Image: Decodable {
            let reference: String
        }

        struct Port: Decodable {
            let hostAddress: String
            let hostPort: Int
            /// The number of consecutive ports, starting at `hostPort`.
            let count: Int
            let proto: String
        }

        struct Status: Decodable {
            let state: String
        }

        func containerInfo(in source: ContainerSource) -> ContainerInfo {
            let (state, description) = stateAndDescription
            return ContainerInfo(
                ref: ContainerRef(source: source, containerID: id),
                name: id,
                image: configuration.image.reference,
                state: state,
                status: description,
                group: ComposeLabelSet.all.lazy.compactMap { $0.membership(of: id, labels: configuration.labels) }.first,
                ports: publishedPorts,
                actions: [.start, .stop]
            )
        }

        /// The description has no duration, because each change of the text rebuilds
        /// the open menu and closes its submenus.
        private var stateAndDescription: (ContainerState, String) {
            switch status.state {
            case "running": (.running, String(localized: "Running", bundle: #bundle, comment: "Status of a container that runs."))
            case "stopping": (.running, String(localized: "Stopping", bundle: #bundle, comment: "Status of a container that is about to stop."))
            case "stopped": (.exited, String(localized: "Stopped", bundle: #bundle, comment: "Status of a container that is stopped."))
            default: (.unknown, String(localized: "Unknown", bundle: #bundle, comment: "Status of a container whose state the engine does not know."))
            }
        }

        /// The browser can open only TCP ports.
        private var publishedPorts: [PublishedPort] {
            PublishedPort.unique(configuration.publishedPorts.filter { $0.proto == "tcp" }.flatMap { port in
                let host = PublishedPort.localHost(listeningOn: port.hostAddress)
                return (0..<max(port.count, 0)).map { PublishedPort(hostPort: port.hostPort + $0, host: host) }
            })
        }
    }

    /// Returns the containers with the newest first. The CLI lists them in no fixed order.
    static func containers(from output: String) throws -> [Container] {
        try JSONDecoder().decode([Container].self, from: Data(output.utf8))
            // The dates are in ISO 8601 format and in UTC, so their text sorts by time.
            .sorted { ($1.configuration.creationDate, $0.id) < ($0.configuration.creationDate, $1.id) }
    }
}
