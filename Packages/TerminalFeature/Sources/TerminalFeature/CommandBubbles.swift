import DesignSystem
import PluggedInCore
import SwiftUI

/// Each command as a bubble, with what it printed below.
struct CommandBubbles: View {
    let transcript: CommandTranscript
    let watcher: WorkWatcher
    @State private var command = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(transcript.entries) { EntryView(entry: $0) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .background(.page)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if transcript.isRunning { WatchButton(watcher: watcher, host: transcript.host, watch: watch) }
                if command.isEmpty, !transcript.isRunning { suggestions.avoidingVerticalFold() }
                bar
            }
        }
    }

    private var suggestions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(transcript.host.platform.suggestedCommands, id: \.self) { suggestion in
                    Button {
                        transcript.run(suggestion)
                    } label: {
                        Text(verbatim: suggestion)
                            .textRole(.status)
                            .foregroundStyle(.ink)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(.quietFill, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    private var bar: some View {
        BottomBar(prompt, text: $command, submit: run) {
            if transcript.isRunning {
                Button("Stop", systemImage: "stop.fill", action: transcript.stop)
                    .buttonStyle(.round(44, isProminent: true))
            } else {
                Button("Run", systemImage: "arrow.up", action: run)
                    .buttonStyle(.round(44, isProminent: true))
                    .disabled(command.allSatisfy(\.isWhitespace))
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.asciiCapable)
        .submitLabel(.go)
    }

    private var prompt: String {
        let name = transcript.folder?.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last
        return name.map { "Run in \($0)" } ?? "Run on \(transcript.host.name)"
    }

    private func watch() async -> WorkWatcher.Answer {
        guard transcript.isRunning, let command = transcript.entries.last?.command else {
            return .nothingRuns
        }
        return await watcher.watch(command, on: transcript.host) { try await transcript.waitForEnd() }
    }

    private func run() {
        guard !transcript.isRunning else { return }
        transcript.run(command)
        command = ""
    }
}

private struct EntryView: View {
    @ScaledMetric(relativeTo: .footnote) private var size = 13
    let entry: CommandTranscript.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: entry.command)
                .textRole(.body)
                .foregroundStyle(.ink)
                .textSelection(.enabled)
                .padding(.vertical, 11)
                .padding(.horizontal, 17)
                .background(.quietFill, in: .rect(cornerRadius: 22))
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)
            result
        }
    }

    @ViewBuilder
    private var result: some View {
        switch entry.state {
        case .running: ProgressView().accessibilityLabel("Running")
        case .stopped: note("Stopped")
        case .failed(let reason): note(reason)
        case .finished(let output, let exitStatus, let isCut):
            if isCut { note("Only the end is shown.") }
            if !output.isEmpty {
                Text(verbatim: output)
                    .font(.system(size: size, design: .monospaced))
                    .lineSpacing(size * 0.4)
                    .foregroundStyle(.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if exitStatus != 0 {
                note(exitStatus.map { "Ended with code \($0)" } ?? "Ended early")
            } else if output.isEmpty {
                note("Done")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).textRole(.status).foregroundStyle(.quietText)
    }
}

extension HostPlatform {
    /// Safe to run anywhere: they only read.
    fileprivate var suggestedCommands: [String] {
        switch self {
        case .macOS: ["ls", "uptime", "df -h", "sw_vers"]
        case .linux: ["ls", "uptime", "df -h", "free -h"]
        case .windows: ["ls", "Get-Volume", "hostname"]
        }
    }
}
