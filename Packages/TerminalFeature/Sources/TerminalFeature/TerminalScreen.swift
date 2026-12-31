import DesignSystem
import PluggedInCore
import SwiftUI

/// Runs commands on one computer, as separate bubbles or in a full terminal.
public struct TerminalScreen: View {
    @State private var transcript: CommandTranscript
    /// Kept for each computer, so that coming back leads to the terminal that is still running there.
    @AppStorage private var showsFullTerminal: Bool
    private let host: Host
    private let connector: any HostConnecting
    private let watcher: WorkWatcher

    public init(host: Host, connector: any HostConnecting, watcher: WorkWatcher) {
        self.host = host
        self.connector = connector
        self.watcher = watcher
        _showsFullTerminal = AppStorage(wrappedValue: false, "fullTerminal.\(host.id)")
        _transcript = State(initialValue: CommandTranscript(host: host, connector: connector))
    }

    public var body: some View {
        Group {
            if showsFullTerminal {
                FullTerminal(host: host, connector: connector, watcher: watcher)
            } else {
                CommandBubbles(transcript: transcript, watcher: watcher)
            }
        }
        .navigationTitle(host.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(
                showsFullTerminal ? "Single commands" : "Full terminal",
                systemImage: showsFullTerminal ? "text.bubble" : "arrow.up.left.and.arrow.down.right"
            ) { showsFullTerminal.toggle() }
        }
        .onDisappear(perform: transcript.stop)
    }
}

/// A terminal with a shell that stays open.
private struct FullTerminal: View {
    @State private var model: TerminalModel
    @State private var isConfirmingEnd = false
    @AppStorage("keepsTerminalRunning") private var keepsRunning = true
    @AppStorage(TerminalFontSize.key) private var storedFontSize = TerminalFontSize.standard
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private let watcher: WorkWatcher

    init(host: Host, connector: any HostConnecting, watcher: WorkWatcher) {
        self.watcher = watcher
        let keepsRunning = UserDefaults.standard.object(forKey: "keepsTerminalRunning") as? Bool ?? true
        _model = State(
            initialValue: TerminalModel(host: host, connector: connector, keepsRunning: keepsRunning)
        )
    }

    private var fontSize: Binding<Double> {
        Binding {
            TerminalFontSize.clamped(storedFontSize)
        } set: {
            storedFontSize = TerminalFontSize.clamped($0)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ShellViewContainer(model: model, fontSize: fontSize, isFocused: model.phase == .connected)
                .padding(.horizontal, 4)
            if let request = model.clipboardRequest {
                ClipboardRequestBar(request: request, copy: copyRequestedText, ignore: model.refuseClipboard)
            }
            TerminalStatusBar(
                hostName: model.host.name,
                phase: model.phase,
                isKept: model.kept != nil,
                reconnect: model.reconnect
            )
            if model.phase == .connected {
                if let kept = model.kept {
                    WatchButton(watcher: watcher, host: model.host) {
                        await watcher.watch(kept, on: model.host)
                    }
                }
                KeyRow(model: model).avoidingVerticalFold()
            }
        }
        .overlay {
            if case .failed(let problem) = model.phase {
                TerminalProblemView(hostName: model.host.name, problem: problem, tryAgain: model.reconnect)
            }
        }
        .background(Color(uiColor: ShellView.background), ignoresSafeAreaEdges: .all)
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            TerminalMenu(
                size: fontSize,
                keepsRunning: $keepsRunning,
                canKeep: model.host.platform != .windows,
                end: model.kept == nil ? nil : { isConfirmingEnd = true }
            )
        }
        .onChange(of: keepsRunning) { model.keepsRunning = keepsRunning }
        .alert("End this terminal?", isPresented: $isConfirmingEnd) {
            Button("End", role: .destructive) { Task { await model.end() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything that runs in it on \(model.host.name) stops.")
        }
        .onAppear(perform: model.resume)
        .onDisappear(perform: model.stop)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.appDidEnterBackground()
            case .active: model.appDidBecomeActive()
            default: break
            }
        }
        .modifier(TerminalQuestions(model: model, openURL: openURL))
    }

    private func copyRequestedText() {
        guard let request = model.takeClipboardRequest() else { return }
        UIPasteboard.general.string = request.text
    }
}

private struct TerminalMenu: View {
    @Binding var size: Double
    @Binding var keepsRunning: Bool
    let canKeep: Bool
    /// `nil` when the terminal ends by itself.
    let end: (() -> Void)?

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            ControlGroup {
                Button("Smaller", systemImage: "textformat.size.smaller") { size -= 1 }
                    .disabled(size <= TerminalFontSize.range.lowerBound)
                Button("Larger", systemImage: "textformat.size.larger") { size += 1 }
                    .disabled(size >= TerminalFontSize.range.upperBound)
            }
            .menuActionDismissBehavior(.disabled)
            Button("Standard Size") { size = TerminalFontSize.standard }
            if canKeep {
                Section {
                    Toggle(isOn: $keepsRunning) {
                        Text("Keep running")
                        Text("Goes on when you leave the app")
                    }
                    if let end {
                        Button("End terminal", systemImage: "xmark", role: .destructive, action: end)
                    }
                }
            }
        }
    }
}

/// Questions the owner has to answer before something leaves the terminal or runs in it.
private struct TerminalQuestions: ViewModifier {
    @Bindable var model: TerminalModel
    let openURL: OpenURLAction

    func body(content: Content) -> some View {
        content
            .alert(
                model.linkRequest?.site.map { "Open \($0)?" } ?? "This app can't open this link",
                isPresented: isPresent($model.linkRequest),
                presenting: model.linkRequest
            ) { request in
                if let url = request.url {
                    Button("Open") { openURL(url) }
                }
                Button("Copy Address") { UIPasteboard.general.string = request.address }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                Text(verbatim: request.address)
            }
            .alert(
                "Paste \(model.pasteRequest?.lineCount ?? 0) lines?",
                isPresented: isPresent($model.pasteRequest),
                presenting: model.pasteRequest
            ) { request in
                Button("Paste") { model.confirm(request) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The computer may run each line as soon as it arrives.")
            }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding {
            value.wrappedValue != nil
        } set: { isPresented in
            if !isPresented { value.wrappedValue = nil }
        }
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            TerminalScreen(
                host: .samples[0],
                connector: FakeHostConnector(),
                watcher: WorkWatcher(connector: FakeHostConnector())
            )
        }
    }
#endif
