import AppKit
import AsyncAlgorithms
import ContainerCore
import SwiftUI

/// One window per container. Opening the logs of a container that already
/// has a window brings that window to the front.
public struct ContainerLogsWindow: Scene {
    let store: ContainerStore

    public init(store: ContainerStore) {
        self.store = store
    }

    public var body: some Scene {
        WindowGroup(LocalizedStringResource("Logs", bundle: #bundle, comment: "Name of the container log window group."), for: ContainerRef.self) { $ref in
            if let ref {
                ContainerLogView(store: store, ref: ref)
                    .showsAppInDockWhileVisible()
                    .bringsWindowToFront()
            }
        }
        .defaultSize(width: 900, height: 540)
        .restorationBehavior(.disabled)
    }
}

enum StreamEnd: Equatable {
    case finished
    case failed(String)
}

struct LogLine: Identifiable {
    let id: Int
    let text: String
    /// A line that the window adds itself, such as the separator of two streams.
    /// The container did not write it.
    var isNotice = false
}

struct ContainerLogView: View {
    let store: ContainerStore
    let ref: ContainerRef

    @State private var lines: [LogLine] = []
    @State private var nextLineID = 0
    @State private var connection = 0
    @State private var streamEnd: StreamEnd?
    @State private var lastRawLine: String?
    @State private var isTailing = true

    /// The window keeps at most this many lines, so a noisy container
    /// cannot make the window use unlimited memory.
    private static let maxLines = 10_000

    /// While the tailing is stopped, the window keeps up to this many lines, because
    /// a removal of old lines can move the text that the person reads.
    private static let maxLinesWhileStopped = 2 * maxLines

    private static let resumeDelay: Duration = .seconds(1)

    var body: some View {
        VStack(spacing: 0) {
            LogTextView(lines: lines, isTailing: $isTailing)
            if let streamEnd {
                HStack {
                    switch streamEnd {
                    case .finished:
                        Text("The log stream ended.", bundle: #bundle, comment: "Shown at the bottom of the log window when the log stream stops.")
                    case .failed(let message):
                        Text(message)
                    }
                    Spacer()
                    Button(LocalizedStringResource("Reconnect", bundle: #bundle, comment: "Button that restarts the log stream.")) {
                        connection += 1
                    }
                }
                .padding()
                .background(.bar)
            }
        }
        .navigationTitle(Text("\(containerName) (\(ref.source.displayName))", bundle: #bundle, comment: "Log window title. The first value is the container name. The second value is the Docker context."))
        .toolbar {
            Button(LocalizedStringResource("Follow", bundle: #bundle, comment: "Toolbar button that shows the end of the log again and keeps the newest lines visible."), systemImage: "chevron.down.2") {
                isTailing = true
            }
            .disabled(isTailing)
            .help(Text("Follow the newest lines", bundle: #bundle, comment: "Tooltip of the toolbar button that shows the end of the log again and keeps the newest lines visible."))
            Button(LocalizedStringResource("Save…", bundle: #bundle, comment: "Toolbar button that saves all log lines to a file."), systemImage: "square.and.arrow.down", action: save)
                .help(Text("Save all lines to a file", bundle: #bundle, comment: "Tooltip of the toolbar button that saves all log lines to a file."))
            Button(LocalizedStringResource("Copy All", bundle: #bundle, comment: "Toolbar button that copies all log lines."), systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(lines.map(\.text).joined(separator: "\n"), forType: .string)
            }
            .help(Text("Copy all lines to the clipboard", bundle: #bundle, comment: "Tooltip of the toolbar button that copies all log lines."))
            Button(LocalizedStringResource("Clear", bundle: #bundle, comment: "Toolbar button that removes all log lines from the window."), systemImage: "trash") {
                lines.removeAll()
                isTailing = true
            }
            .help(Text("Remove all lines from this window", bundle: #bundle, comment: "Tooltip of the toolbar button that removes all log lines from the window. The container keeps its log."))
        }
        .task(id: connection) {
            await follow()
        }
        .task(id: shouldResume) {
            await resumeAfterRestart()
        }
    }

    private var containerName: String {
        store.container(for: ref)?.name ?? ref.containerID
    }

    /// The file contains the lines at the moment the person chose to save, so the
    /// method reads them before it shows the panel.
    private func save() {
        let text = lines.map { "\($0.text)\n" }.joined()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(containerName).log"
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// A stream that ended while the container ran is the stream of an earlier run.
    private var shouldResume: Bool {
        streamEnd == .finished && store.container(for: ref)?.state == .running
    }

    /// The store can report the new state of a container a moment after the stream ends,
    /// so the window waits before it checks again. A stream that ends again at once
    /// is therefore tried at most once per delay.
    private func resumeAfterRestart() async {
        guard shouldResume else {
            return
        }
        try? await Task.sleep(for: Self.resumeDelay)
        if !Task.isCancelled && shouldResume {
            connection += 1
        }
    }

    /// The window keeps its lines when it follows the log again, so that the
    /// output before a stop stays visible. A new stream starts after the last line.
    private func follow() async {
        var needsNotice = !lines.isEmpty
        streamEnd = nil
        do {
            // Adding each line in its own update makes the scroll view lay out and
            // scroll once per line, so the initial tail would visibly scroll past.
            // The window adds all lines that arrive within one interval together.
            let batches = await store.logs(for: ref, after: lastRawLine).chunks(ofCount: Self.maxLines, or: .repeating(every: .milliseconds(100)))
            for try await batch in batches where !batch.isEmpty {
                if needsNotice && connection > 0 {
                    appendNotice()
                }
                needsNotice = false
                append(batch)
            }
            streamEnd = .finished
        } catch is CancellationError {
        } catch {
            streamEnd = .failed(error.localizedDescription)
        }
    }

    /// Separates the lines of an earlier stream from the lines of a later one.
    private func appendNotice() {
        let text = String(localized: "Log stream resumed", bundle: #bundle, comment: "Line in the log window that separates the lines before a restart of the log stream from the lines after it.")
        lines.append(LogLine(id: nextLineID, text: text, isNotice: true))
        nextLineID += 1
    }

    private func append(_ batch: [String]) {
        lines += batch.enumerated().map { offset, text in
            LogLine(id: nextLineID + offset, text: text.removingANSIEscapeSequences())
        }
        nextLineID += batch.count
        lastRawLine = batch.last
        let limit = isTailing ? Self.maxLines : Self.maxLinesWhileStopped
        if lines.count > limit {
            lines.removeFirst(lines.count - limit)
        }
    }
}

extension String {
    /// Many containers color their output with ANSI escape sequences.
    /// The log window shows plain text, so it removes them.
    func removingANSIEscapeSequences() -> String {
        // Most lines have no escape character, and the regex is slow on the main thread.
        guard utf8.contains(0x1B) else {
            return self
        }
        return replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "")
    }
}
