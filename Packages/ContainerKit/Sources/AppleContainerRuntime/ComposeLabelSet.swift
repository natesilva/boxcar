import ContainerCore

/// The names of the labels that a Compose tool sets on its containers. Apple Container
/// has no Compose support, so each tool chooses its own names.
struct ComposeLabelSet {
    let project: String
    var service: String?
    var workingDirectory: String?

    /// In order of preference. A container with the project labels of several sets
    /// belongs to the project of the first set.
    static let all = [
        ComposeLabelSet(project: "com.docker.compose.project", service: "com.docker.compose.service"),
        ComposeLabelSet(project: "com.compose.project", service: "com.compose.service"),
        ComposeLabelSet(
            project: "com.apple.container.compose.project",
            service: "com.apple.container.compose.service",
            workingDirectory: "com.apple.container.compose.project.working-directory"
        ),
        ComposeLabelSet(project: "opossum.project"),
        ComposeLabelSet(project: "mdocker.project", service: "mdocker.service"),
    ]

    /// The container's membership in a project, or `nil` if the container does not have
    /// this set's project label. The app offers no actions on the project, because
    /// Apple Container cannot control a project as a whole.
    func membership(of containerName: String, labels: [String: String]) -> GroupMembership? {
        guard let projectName = labels[project] else {
            return nil
        }
        return GroupMembership(
            groupName: projectName,
            memberName: service.flatMap { labels[$0] } ?? containerName,
            workingDirectory: workingDirectory.flatMap { labels[$0] },
            actions: []
        )
    }
}
