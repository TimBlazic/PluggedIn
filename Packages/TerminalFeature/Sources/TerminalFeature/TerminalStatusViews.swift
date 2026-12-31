import DesignSystem
import PluggedInCore
import SwiftUI

/// Says what the connection is doing while the text above it stays readable.
struct TerminalStatusBar: View {
    let hostName: String
    let phase: TerminalModel.Phase
    let isKept: Bool
    let reconnect: () -> Void

    var body: some View {
        switch phase {
        case .connected, .failed: EmptyView()
        case .connecting:
            bar {
                ProgressView()
                Text("Connecting to \(hostName)")
            }
        case .ended:
            bar {
                Text("The shell has ended")
                Spacer()
                Button("New Shell", action: reconnect)
            }
        case .lost(let problem):
            bar {
                VStack(alignment: .leading) {
                    Text(problem.title(for: hostName)).bold()
                    Text(isKept ? "What you started keeps running on \(hostName)." : problem.message)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reconnect", action: reconnect)
            }
        }
    }

    private func bar(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12, content: content)
            .font(.subheadline)
            .buttonStyle(.small(.main))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.1))
    }
}

/// Explains why there is no terminal. A computer with an unexpected identity offers no way to go on.
struct TerminalProblemView: View {
    let hostName: String
    let problem: TerminalProblem
    let tryAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(
                problem.title(for: hostName),
                systemImage: problem.isAboutIdentity ? "exclamationmark.shield" : "exclamationmark.triangle"
            )
        } description: {
            Text(problem.message)
            if let fingerprint = problem.fingerprint {
                Text("Identity it showed:")
                // On one line, because a line break would add a hyphen that isn't part of it.
                Text(verbatim: fingerprint.description)
                    .font(.footnote.monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .textSelection(.enabled)
            }
        } actions: {
            if problem.canTryAgain {
                Button("Try Again", action: tryAgain).buttonStyle(.small(.main))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: ShellView.background))
    }
}

/// Asks before text from the computer replaces what is on the clipboard.
struct ClipboardRequestBar: View {
    let request: ClipboardRequest
    let copy: () -> Void
    let ignore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A program wants to copy \(request.text.count) characters").font(.subheadline.bold())
            Text(request.text.prefix(500).description.showingInvisibleCharacters)
                .font(.footnote.monospaced())
                .lineLimit(3)
            HStack {
                Button("Copy", action: copy).buttonStyle(.small(.main))
                Button("Don't Allow", action: ignore).buttonStyle(.small(.second))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.1))
    }
}
