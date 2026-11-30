import AppKit
import AppleContainerRuntime
import ContainerCore
import ContainerUI
import DockerRuntime
import SwiftUI

@main struct BoxcarApp: App {
    @State private var store: ContainerStore
    @AppStorage(DockerSettings.hideEmptyContextsKey) private var hidesEmptyContexts = false
    private let updater = Updater()

    init() {
        let appleContainer = AppleContainerRuntime()
        let docker = DockerCLIRuntime(
            locator: DockerCLILocator(selection: { DockerSettings.selection() }),
            reportsMissingCLI: { DockerSettings.selection() != .automatic || !appleContainer.isInstalled }
        )
        let containerStore = ContainerStore(runtimes: [docker, appleContainer])
        store = containerStore
        Task { await containerStore.start() }
        _ = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            Task { await containerStore.refresh() }
        }
        _ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { containerStore.shutdown() }
        }
    }

    var body: some Scene {
        MenuBarExtra("Boxcar", systemImage: "rectangle.stack") {
            ShellMenu {
                ContainerMenuContent(store: store, hidesEmptySources: hidesEmptyContexts)
            }
        }
        .menuBarExtraStyle(.menu)

        ContainerLogsWindow(store: store)

        Settings {
            SettingsView(store: store, updater: updater)
        }
    }
}
