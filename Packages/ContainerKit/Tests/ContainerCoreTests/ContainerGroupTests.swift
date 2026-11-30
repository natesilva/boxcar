@testable import ContainerCore
import Testing

@MainActor
struct ContainerGroupTests {
    private let source = ContainerSource(runtimeID: "memory", name: "local")

    private func container(_ name: String, _ state: ContainerState, group: String? = nil, memberName: String? = nil) -> ContainerInfo {
        ContainerInfo(
            ref: ContainerRef(source: source, containerID: name),
            name: name,
            image: "alpine",
            state: state,
            status: "",
            group: group.map { GroupMembership(groupName: $0, memberName: memberName ?? "\(name)-service") }
        )
    }

    private func summary(of containers: [ContainerInfo]) -> [String] {
        ContainerSection(source: source, containers: containers, errorMessage: nil).items.map { item in
            switch item {
            case .container(let container): container.name
            case .group(let group): "\(group.ref.name)[\(group.containers.map(\.name).joined(separator: ","))]"
            }
        }
    }

    @Test func itemsCollectGroupMembersAndSortGroupsWithSingleContainers() {
        let containers = [
            container("solo", .running),
            container("db", .exited, group: "shop"),
            container("Other", .exited),
            container("app", .running, group: "shop"),
        ]

        #expect(summary(of: containers) == ["Other", "shop[app,db]", "solo"])
    }

    @Test func itemsCompareNumbersInNamesByValue() {
        let containers = [container("web-10", .running), container("web-2", .running)]

        #expect(summary(of: containers) == ["web-2", "web-10"])
    }

    @Test func groupMembersAreSortedByMemberNameAndThenByName() {
        let containers = [
            container("a", .running, group: "shop", memberName: "web"),
            container("shop-db-10", .running, group: "shop", memberName: "db"),
            container("z", .running, group: "shop", memberName: "api"),
            container("shop-db-2", .running, group: "shop", memberName: "db"),
        ]

        #expect(summary(of: containers) == ["shop[z,shop-db-2,shop-db-10,a]"])
    }

    @Test func groupComesBeforeAContainerOfTheSameName() {
        let containers = [container("shop", .running), container("app", .running, group: "shop")]

        #expect(summary(of: containers) == ["shop[app]", "shop"])
    }

    @Test func groupAllowsActionWhenAnyMemberAllowsIt() {
        let ref = ContainerGroupRef(source: source, name: "shop")
        let partial = ContainerGroup(ref: ref, containers: [container("app", .running, group: "shop"), container("db", .exited, group: "shop")])
        let stopped = ContainerGroup(ref: ref, containers: [container("app", .exited, group: "shop")])

        #expect(partial.conditionCounts == [.normal: 1, .inactive: 1])
        #expect(partial.allows(.start) && partial.allows(.stop) && partial.allows(.restart))
        #expect(stopped.allows(.start) && !stopped.allows(.stop))
    }

    @Test func groupWorkingDirectoryComesFromAMember() {
        let ref = ContainerGroupRef(source: source, name: "shop")
        let member = ContainerInfo(
            ref: ContainerRef(source: source, containerID: "app"),
            name: "app",
            image: "alpine",
            state: .running,
            status: "",
            group: GroupMembership(groupName: "shop", memberName: "app", workingDirectory: "/Users/test/shop")
        )
        let group = ContainerGroup(ref: ref, containers: [container("db", .running, group: "shop"), member])

        #expect(group.workingDirectory?.path == "/Users/test/shop")
        #expect(ContainerGroup(ref: ref, containers: [container("db", .running, group: "shop")]).workingDirectory == nil)
    }

    @Test(arguments: [ContainerAction.allCases, []])
    func groupHasTheActionsOfItsMembers(actions: [ContainerAction]) {
        let member = ContainerInfo(
            ref: ContainerRef(source: source, containerID: "app"),
            name: "app",
            image: "alpine",
            state: .running,
            status: "",
            group: GroupMembership(groupName: "shop", memberName: "app", actions: actions)
        )
        let group = ContainerGroup(ref: ContainerGroupRef(source: source, name: "shop"), containers: [member])

        #expect(group.actions == actions)
    }

    @Test func groupMembershipHasAllActionsByDefault() {
        let group = ContainerGroup(ref: ContainerGroupRef(source: source, name: "shop"), containers: [container("app", .running, group: "shop")])

        #expect(group.actions == ContainerAction.allCases)
    }

    @Test func publishedPortHasLocalAddressAndURL() {
        let port = PublishedPort(hostPort: 5173)

        #expect(port.address == "localhost:5173")
        #expect(port.url?.absoluteString == "http://localhost:5173")
    }

    @Test(arguments: [
        ("build.example.com", "build.example.com:5173"),
        ("2001:db8::1", "[2001:db8::1]:5173"),
    ])
    func publishedPortOfARemoteHostHasItsAddressAndURL(host: String, address: String) {
        let port = PublishedPort(hostPort: 5173, host: host)

        #expect(port.address == address)
        #expect(port.url?.absoluteString == "http://\(address)")
    }

    @Test func groupActionUpdatesAllMembers() async throws {
        let runtime = InMemoryRuntime(
            id: "memory",
            displayName: "Memory",
            sources: [source],
            containers: [container("app", .exited, group: "shop"), container("db", .exited, group: "shop"), container("solo", .exited)]
        )
        let store = ContainerStore(runtimes: [runtime])
        await store.refresh()
        guard case .group(let group) = try #require(store.sections.first?.items.first) else {
            Issue.record("Expected a group as the first item")
            return
        }

        await store.perform(.start, on: group)

        let states = store.sections[0].containers.map { "\($0.name)=\($0.state.rawValue)" }
        #expect(states == ["app=running", "db=running", "solo=exited"])
        #expect(store.pendingGroupActions.isEmpty)
    }
}
