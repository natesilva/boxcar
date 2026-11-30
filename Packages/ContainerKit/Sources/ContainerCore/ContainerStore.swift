import Foundation
import Observation

public struct ContainerSection: Identifiable, Equatable, Sendable {
    public let source: ContainerSource
    public let containers: [ContainerInfo]
    public let errorMessage: String?
    /// More about the error, for example the full message that `errorMessage` summarizes.
    public internal(set) var errorDetail: String? = nil
    /// A web page that helps to resolve the error.
    public internal(set) var helpURL: URL? = nil
    /// Whether the section waits for its first result.
    public internal(set) var isLoading = false
    /// Whether the section reports that a runtime could not list its sources.
    public internal(set) var isRuntimeFailure = false

    public var id: ContainerSource.ID { source.id }

    /// Whether a menu that omits sources without containers can omit this section.
    /// A runtime failure stays visible, because no other section reports it.
    public var isOmittable: Bool { containers.isEmpty && !isRuntimeFailure }

    /// The section's containers, with the members of each group collected into one item.
    /// The items are sorted by name, and the members of a group by member name.
    /// A second sort key keeps the order the same when two names are equal.
    public var items: [ContainerSectionItem] {
        let containersByGroup = Dictionary(grouping: containers, by: \.groupRef)
        let items = containersByGroup.flatMap { groupRef, members -> [ContainerSectionItem] in
            guard let groupRef else {
                return members.map(ContainerSectionItem.container)
            }
            let sortedMembers = members.sorted(using: [
                KeyPathComparator(\ContainerInfo.memberName, comparator: .localizedStandard),
                KeyPathComparator(\ContainerInfo.name, comparator: .localizedStandard),
            ])
            return [.group(ContainerGroup(ref: groupRef, containers: sortedMembers))]
        }
        return items.sorted(using: [
            KeyPathComparator(\ContainerSectionItem.name, comparator: .localizedStandard),
            KeyPathComparator(\ContainerSectionItem.kindOrder),
        ])
    }
}

public struct ContainerGroup: Identifiable, Equatable, Sendable {
    public let ref: ContainerGroupRef
    public let containers: [ContainerInfo]

    public var id: ContainerGroupRef { ref }

    /// The directory that holds the group's definition, if the runtime reports it.
    public var workingDirectory: URL? {
        containers.lazy.compactMap { $0.group?.workingDirectory }.first.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// The number of member containers in each condition. Conditions without members have no entry.
    public var conditionCounts: [ContainerCondition: Int] {
        containers.reduce(into: [:]) { counts, container in
            counts[container.condition, default: 0] += 1
        }
    }

    /// The actions that the runtime can perform on the whole group.
    public var actions: [ContainerAction] {
        ContainerAction.allCases.filter { action in
            containers.contains { $0.group?.actions.contains(action) == true }
        }
    }

    public func allows(_ action: ContainerAction) -> Bool {
        containers.contains { $0.state.allows(action) }
    }
}

public enum ContainerSectionItem: Identifiable, Equatable, Sendable {
    case container(ContainerInfo)
    case group(ContainerGroup)

    public enum ID: Hashable {
        case container(ContainerRef)
        case group(ContainerGroupRef)
    }

    public var id: ID {
        switch self {
        case .container(let container): .container(container.ref)
        case .group(let group): .group(group.ref)
        }
    }

    public var name: String {
        switch self {
        case .container(let container): container.name
        case .group(let group): group.ref.name
        }
    }

    /// Places a group before a container of the same name.
    fileprivate var kindOrder: Int {
        switch self {
        case .group: 0
        case .container: 1
        }
    }
}

@MainActor
@Observable
public final class ContainerStore {
    public private(set) var sections: [ContainerSection] = []
    public private(set) var hasLoaded = false
    public private(set) var pendingActions: Set<ContainerRef> = []
    public private(set) var pendingGroupActions: Set<ContainerGroupRef> = []
    public private(set) var lastActionError: String?

    private let runtimes: [any ContainerRuntime]
    private let retryDelay: Duration
    private let maxRetryDelay: Duration

    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var watchers: [ContainerSource: Task<Void, Never>] = [:]
    @ObservationIgnored private var refreshing: Set<ContainerSource> = []
    @ObservationIgnored private var refreshAgain: Set<ContainerSource> = []
    /// Loads can finish in a different order than they start. Each load has a number,
    /// so that an older load does not replace the results of a newer one.
    @ObservationIgnored private var loadCount = 0
    @ObservationIgnored private var sourceListLoad = 0
    @ObservationIgnored private var sectionLoads: [ContainerSource.ID: Int] = [:]

    /// - Parameters:
    ///   - retryDelay: The time to wait before the store watches a source again after
    ///     its change stream ends, for example because the engine stopped.
    ///   - maxRetryDelay: The delay doubles while the source stays unreachable, up to this time.
    public init(runtimes: [any ContainerRuntime], retryDelay: Duration = .seconds(10), maxRetryDelay: Duration = .seconds(300)) {
        self.runtimes = runtimes
        self.retryDelay = retryDelay
        self.maxRetryDelay = maxRetryDelay
    }

    /// Loads all sources and then keeps each source current from its change stream until `stop()`.
    public func start() async {
        isWatching = true
        await refresh()
    }

    public func stop() {
        isWatching = false
        watchers.values.forEach { $0.cancel() }
        watchers = [:]
    }

    /// Stops change streams and the runtimes' background processes synchronously.
    /// The app calls this when it terminates.
    public func shutdown() {
        stop()
        runtimes.forEach { $0.shutdown() }
    }

    public func container(for ref: ContainerRef) -> ContainerInfo? {
        sections.lazy.flatMap(\.containers).first { $0.ref == ref }
    }

    public func logs(for ref: ContainerRef, after lastLine: String? = nil) async -> AsyncThrowingStream<String, any Error> {
        guard let runtime = runtime(for: ref.source) else {
            return AsyncThrowingStream { $0.finish() }
        }
        return await runtime.logs(for: ref, after: lastLine)
    }

    /// Lists the sources, sorted by display name, and then loads them in parallel. Each section shows its result
    /// when it arrives, so a slow or unreachable source does not delay the others.
    /// Until then, the section keeps its earlier result.
    public func refresh() async {
        let load = nextLoad()
        var listedSections: [ContainerSection] = []
        var listedSources: [ContainerSource] = []
        for runtime in runtimes {
            do {
                let sources = try await runtime.sources()
                listedSources += sources
                listedSections += sources.map { ContainerSection(source: $0, containers: [], errorMessage: nil, isLoading: true) }
            } catch {
                let source = ContainerSource(runtimeID: runtime.id, name: runtime.displayName)
                var section = Self.errorSection(for: source, error)
                section.isRuntimeFailure = true
                listedSections.append(section)
            }
        }
        guard load > sourceListLoad else {
            return
        }
        sourceListLoad = load
        listedSections.sort(using: KeyPathComparator(\ContainerSection.source.displayName, comparator: .localizedStandard))
        let updatedSections = listedSections.map { listed in
            listed.isLoading ? sections.first { $0.source == listed.source } ?? listed : listed
        }
        if sections != updatedSections {
            sections = updatedSections
        }
        hasLoaded = true
        if isWatching {
            updateWatchers(for: listedSources)
        }
        await withTaskGroup(of: Void.self) { group in
            for source in listedSources {
                group.addTask {
                    await self.refreshSection(source)
                }
            }
        }
    }

    public func perform(_ action: ContainerAction, on container: ContainerInfo) async {
        guard let runtime = runtime(for: container.ref.source) else {
            return
        }
        pendingActions.insert(container.ref)
        do {
            try await runtime.perform(action, on: container.ref)
            lastActionError = nil
        } catch {
            lastActionError = "\(container.name): \(error.localizedDescription)"
        }
        pendingActions.remove(container.ref)
        await refreshSection(container.ref.source)
    }

    public func perform(_ action: ContainerAction, on group: ContainerGroup) async {
        guard let runtime = runtime(for: group.ref.source) else {
            return
        }
        pendingGroupActions.insert(group.ref)
        do {
            try await runtime.perform(action, on: group.ref)
            lastActionError = nil
        } catch {
            lastActionError = "\(group.ref.name): \(error.localizedDescription)"
        }
        pendingGroupActions.remove(group.ref)
        await refreshSection(group.ref.source)
    }

    /// `refresh()` keeps the error, because the app refreshes each time the menu opens,
    /// which is also when the person reads the error.
    public func clearActionError() {
        lastActionError = nil
    }

    /// A container action is not available while its own action or an action on its group runs.
    public func isBusy(_ container: ContainerInfo) -> Bool {
        pendingActions.contains(container.ref) || container.groupRef.map(pendingGroupActions.contains) == true
    }

    private func runtime(for source: ContainerSource) -> (any ContainerRuntime)? {
        runtimes.first { $0.id == source.runtimeID }
    }

    private func updateWatchers(for sources: [ContainerSource]) {
        let current = Set(sources)
        for (source, watcher) in watchers where !current.contains(source) {
            watcher.cancel()
            watchers[source] = nil
        }
        for source in sources where watchers[source] == nil {
            guard let runtime = runtime(for: source) else {
                continue
            }
            watchers[source] = Task { [weak self, retryDelay, maxRetryDelay] in
                var delay = retryDelay
                var changes = await runtime.changes(in: source)
                while !Task.isCancelled {
                    do {
                        for try await _ in changes {
                            self?.scheduleRefresh(source)
                        }
                    } catch {}
                    try? await Task.sleep(for: delay)
                    guard !Task.isCancelled else {
                        return
                    }
                    // The new stream starts before the refresh, so no change is lost between them.
                    changes = await runtime.changes(in: source)
                    await self?.refreshSection(source)
                    let isUnreachable = self?.sections.first { $0.source == source }?.errorMessage != nil
                    delay = isUnreachable ? min(delay * 2, maxRetryDelay) : retryDelay
                }
            }
        }
    }

    /// Change streams can deliver many events at once, for example when a
    /// Compose project starts. Only one refresh per source runs at a time.
    /// Events that arrive during a refresh cause one more refresh after it.
    private func scheduleRefresh(_ source: ContainerSource) {
        guard refreshing.insert(source).inserted else {
            refreshAgain.insert(source)
            return
        }
        Task {
            repeat {
                refreshAgain.remove(source)
                await refreshSection(source)
            } while refreshAgain.contains(source)
            refreshing.remove(source)
        }
    }

    private func refreshSection(_ source: ContainerSource) async {
        guard let runtime = runtime(for: source) else {
            return
        }
        let load = nextLoad()
        let section = await Self.section(for: source, in: runtime)
        guard load > sectionLoads[source.id, default: 0], let index = sections.firstIndex(where: { $0.source == source }) else {
            return
        }
        sectionLoads[source.id] = load
        // Writing an element of `sections` always notifies observers, so an unchanged
        // section must not be written. A needless notification rebuilds the open menu
        // and closes its submenus.
        if sections[index] != section {
            sections[index] = section
        }
    }

    private func nextLoad() -> Int {
        loadCount += 1
        return loadCount
    }

    private nonisolated static func section(for source: ContainerSource, in runtime: any ContainerRuntime) async -> ContainerSection {
        do {
            let containers = try await runtime.containers(in: source)
            return ContainerSection(source: source, containers: containers, errorMessage: nil)
        } catch {
            return errorSection(for: source, error)
        }
    }

    private nonisolated static func errorSection(for source: ContainerSource, _ error: any Error) -> ContainerSection {
        ContainerSection(
            source: source,
            containers: [],
            errorMessage: error.localizedDescription,
            errorDetail: (error as? any LocalizedError)?.failureReason,
            helpURL: (error as? any HelpLinkedError)?.helpURL
        )
    }
}
