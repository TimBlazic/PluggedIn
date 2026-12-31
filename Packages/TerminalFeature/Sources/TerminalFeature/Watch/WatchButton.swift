import DesignSystem
import PluggedInCore
import SwiftUI

/// Offers to tell the owner when the running command is done.
struct WatchButton: View {
    let watcher: WorkWatcher
    let host: Host
    let watch: () async -> WorkWatcher.Answer

    @Environment(\.openURL) private var openURL
    @State private var problem: Problem?
    @State private var isAsking = false

    private var program: String? { watcher.programs[host.id] }

    var body: some View {
        Button(action: tap) {
            Label(title, systemImage: program == nil ? "bell" : "bell.fill")
                .textRole(.status)
                .foregroundStyle(.ink)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(.quietFill, in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(isAsking)
        .padding(.vertical, 4)
        .accessibilityHint(program == nil ? "" : "Stops watching")
        .alert(
            problem?.title ?? "",
            isPresented: Binding {
                problem != nil
            } set: {
                if !$0 { problem = nil }
            },
            presenting: problem
        ) { problem in
            if problem.needsSettings {
                Button("Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text($0.message)
        }
    }

    private var title: String {
        program.map { "Watching \($0)" } ?? "Tell me when it's done"
    }

    private func tap() {
        guard program == nil else { return watcher.stopWatching(host) }
        isAsking = true
        Task {
            problem = Problem(await watch(), hostName: host.name)
            isAsking = false
        }
    }

    private struct Problem {
        let title: String
        let message: String
        var needsSettings = false

        init?(_ answer: WorkWatcher.Answer, hostName: String) {
            switch answer {
            case .watching: return nil
            case .nothingRuns:
                title = "Nothing is running"
                message = "Start a command first, then tap the bell."
            case .notAllowed:
                title = "Notifications are off"
                message = "Allow them for Plugged In in Settings."
                needsSettings = true
            case .failed(let problem):
                title = problem.title(for: hostName)
                message = problem.message
            }
        }
    }
}
