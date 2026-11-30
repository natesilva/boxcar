import DockerRuntime
import Foundation

nonisolated enum DockerCommandSource: String {
    case automatic
    case custom
}

nonisolated enum DockerSettings {
    static let sourceKey = "dockerCommandSource"
    static let customPathKey = "customDockerPath"
    static let hideEmptyContextsKey = "hideEmptyContexts"

    static func selection(defaults: UserDefaults = .standard) -> DockerCLISelection {
        let source = defaults.string(forKey: sourceKey).flatMap(DockerCommandSource.init) ?? .automatic
        switch source {
        case .automatic: return .automatic
        case .custom: return .custom(path: defaults.string(forKey: customPathKey) ?? "")
        }
    }
}
