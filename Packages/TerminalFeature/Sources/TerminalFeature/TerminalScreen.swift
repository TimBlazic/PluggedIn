import PluggedInCore
import SwiftUI

/// A terminal with a shell on one computer.
public struct TerminalScreen: View {
    @State private var model: TerminalModel
    @AppStorage(TerminalFontSize.key) private var storedFontSize = TerminalFontSize.standard
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    public init(host: Host, connector: any HostConnecting) {
        _model = State(initialValue: TerminalModel(host: host, connector: connector))
    }

    private var fontSize: Binding<Double> {
        Binding {
            TerminalFontSize.clamped(storedFontSize)
        } set: {
            storedFontSize = TerminalFontSize.clamped($0)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            ShellViewContainer(model: model, fontSize: fontSize, isFocused: model.phase == .connected)
                .padding(.horizontal, 4)
            if let request = model.clipboardRequest {
                ClipboardRequestBar(request: request, copy: copyRequestedText, ignore: model.refuseClipboard)
            }
            TerminalStatusBar(hostName: model.host.name, phase: model.phase, reconnect: model.reconnect)
            if model.phase == .connected {
                KeyRow(model: model)
            }
        }
        .overlay {
            if case .failed(let problem) = model.phase {
                TerminalProblemView(hostName: model.host.name, problem: problem, tryAgain: model.reconnect)
            }
        }
        .background(Color(uiColor: ShellView.background), ignoresSafeAreaEdges: .all)
        .environment(\.colorScheme, .dark)
        .navigationTitle(model.host.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar { TextSizeMenu(size: fontSize) }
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

private struct TextSizeMenu: View {
    @Binding var size: Double

    var body: some View {
        Menu("Text Size", systemImage: "textformat.size") {
            ControlGroup {
                Button("Smaller", systemImage: "textformat.size.smaller") { size -= 1 }
                    .disabled(size <= TerminalFontSize.range.lowerBound)
                Button("Larger", systemImage: "textformat.size.larger") { size += 1 }
                    .disabled(size >= TerminalFontSize.range.upperBound)
            }
            .menuActionDismissBehavior(.disabled)
            Button("Standard Size") { size = TerminalFontSize.standard }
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
            TerminalScreen(host: .samples[0], connector: FakeHostConnector())
        }
    }
#endif
