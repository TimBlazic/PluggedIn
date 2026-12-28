import DesignSystem
import PluggedInCore
import SwiftUI

/// Adds a computer, or pairs one again.
struct PairingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: PairingModel
    /// The computer to pair again.
    private let host: Host?
    /// A Mac to ask right away, without showing the other ways first.
    private let computer: SharedComputer?

    init(app: AppModel, host: Host? = nil, adding computer: SharedComputer? = nil) {
        self.host = host
        self.computer = computer
        _model = State(initialValue: PairingModel(app: app))
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            PairingStart(host: host)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetAction("Cancel", systemImage: "xmark") { dismiss() }
                    }
                }
                .navigationDestination(for: PairingModel.Step.self, destination: page)
        }
        .environment(model)
        .task {
            if let computer { model.add(computer) }
        }
        .interactiveDismissDisabled(model.isWorking)
        .onDisappear(perform: model.cancel)
        .alert(
            model.problem?.title ?? "",
            isPresented: Binding {
                model.problem != nil
            } set: {
                if !$0 { model.problem = nil }
            },
            presenting: model.problem
        ) { _ in
        } message: {
            Text($0.message)
        }
    }

    @ViewBuilder
    private func page(for step: PairingModel.Step) -> some View {
        switch step {
        case .scan: ScanPage()
        case .type: AddressPage(host: host)
        case .compare(let host, let fingerprint): ComparePage(host: host, fingerprint: fingerprint)
        case .password(let host, let fingerprints): PasswordPage(host: host, fingerprints: fingerprints)
        case .approve(let host, let code): ApprovePage(host: host, checkCode: code) { dismiss() }
        case .done(let host): DonePage(host: host) { dismiss() }
        }
    }
}

private struct PairingStart: View {
    @Environment(AppModel.self) private var app
    @Environment(PairingModel.self) private var model
    let host: Host?

    var body: some View {
        StepPage(title) {
            if found.isEmpty {
                CodeDrawing().frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 8) {
                    ForEach(found) { computer in
                        FoundComputerRow(computer: computer) { model.add(computer) }
                    }
                }
                .disabled(model.isWorking)
                Text(host == nil ? "Another computer" : "Or with a code")
                    .textRole(.header)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 16) {
                step(1, "Connect the computer and this iPhone to Tailscale.")
                step(2, "Run the setup script on the computer.")
                step(3, "Scan the code it shows.")
            }
        } actions: {
            NavigationLink("Open the camera", value: PairingModel.Step.scan).buttonStyle(.wide(.main))
            NavigationLink("Type an address instead", value: PairingModel.Step.type)
                .buttonStyle(.wide(.second))
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: Text {
        if host != nil { return Text("Start on the computer") }
        return Text(found.isEmpty ? "Start on the computer you want to add" : "Add a computer")
    }

    /// Only the same Mac is offered when one is paired again.
    private var found: [SharedComputer] {
        guard let host else { return app.foundComputers }
        return app.sharedComputers.filter { $0.describes(host) }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(number, format: .number).foregroundStyle(.quietText).monospacedDigit()
            Text(text).foregroundStyle(.ink)
        }
        .textRole(.body)
        .accessibilityElement(children: .combine)
    }
}

/// A computer with the code on its screen.
private struct CodeDrawing: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "qrcode")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.black)
                .padding(10)
                .frame(width: 96, height: 96)
                .background(.white, in: .rect(cornerRadius: 10))
                .frame(width: 216, height: 136)
                .background(Color.black, in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.gray.opacity(0.5), lineWidth: 2) }
            UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                .fill(.gray.opacity(0.5))
                .frame(width: 264, height: 10)
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(.quietFill, in: .rect(cornerRadius: 30))
        .accessibilityHidden(true)
    }
}

private struct ScanPage: View {
    @Environment(PairingModel.self) private var model
    @State private var isReady: Bool?

    var body: some View {
        StepPage(Text("Point your iPhone at the computer")) {
            Group {
                switch isReady {
                case true: CodeScanner(found: model.scanned).overlay { CornerMarks().padding(32) }
                case false:
                    ContentUnavailableView(
                        "The camera isn't available",
                        systemImage: "camera",
                        description: Text("Allow the camera in Settings, or type an address.")
                    )
                default: ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { height, _ in
                min(440, max(220, height * 0.65))
            }
            .background(.quietFill)
            .clipShape(.rect(cornerRadius: 38))
        } actions: {
            Button("Type an address instead") { model.path = [.type] }.buttonStyle(.wide(.second))
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { isReady = await CodeScanner.isReady() }
    }
}

private struct CornerMarks: View {
    var body: some View {
        ZStack {
            ForEach(0..<4) { corner in
                CornerMark()
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(Double(corner) * 90))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

nonisolated private struct CornerMark: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 18
        let length: CGFloat = 40
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
            path.addArc(
                tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                tangent2End: CGPoint(x: rect.minX + length, y: rect.minY),
                radius: radius
            )
            path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
        }
    }
}

private struct AddressPage: View {
    @Environment(\.verticalBarEdge) private var edge
    @Environment(PairingModel.self) private var model
    @State private var draft: HostDraft

    init(host: Host?) {
        _draft = State(initialValue: host.map(HostDraft.init) ?? HostDraft())
    }

    var body: some View {
        Form { HostFields(draft: $draft) }
            .scrollContentBackground(.hidden)
            .background(.page)
            .disabled(model.isWorking)
            .navigationTitle("Address")
            .navigationBarTitleDisplayMode(.inline)
            .verticalToolbarItem(placement: .confirmationAction, isPresented: edge != nil) { next }
            .safeAreaInset(edge: .bottom) {
                if edge == nil {
                    next
                        .buttonStyle(.wide(.main))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .avoidingVerticalFold()
                }
            }
    }

    private var next: some View {
        Button {
            if let host = draft.host { model.check(host) }
        } label: {
            if model.isWorking {
                ProgressView()
            } else if edge != nil {
                Label("Next", systemImage: "arrow.forward")
            } else {
                Text("Next")
            }
        }
        .disabled(draft.host == nil || model.isWorking)
    }
}

private struct ComparePage: View {
    @Environment(PairingModel.self) private var model
    let host: Host
    let fingerprint: HostKeyFingerprint

    var body: some View {
        StepPage(Text("Is this \(host.name)?")) {
            Text(
                "Run this on the computer. One of the lines must show exactly the same text, without the spaces."
            )
            .textRole(.body)
            .foregroundStyle(.quietText)
            Text(verbatim: host.platform.fingerprintCommand)
                .font(.footnote.monospaced())
                .foregroundStyle(.ink)
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quietFill, in: .rect(cornerRadius: 20))
            Text(verbatim: fingerprint.grouped)
                .font(.system(size: 27, design: .monospaced))
                .foregroundStyle(.ink)
                .lineSpacing(6)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(Text(verbatim: fingerprint.description))
        } actions: {
            Button("Same on both") { model.confirm(fingerprint, of: host) }.buttonStyle(.wide(.main))
            Button("It's different", action: model.reject).buttonStyle(.wide(.second))
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PasswordPage: View {
    @Environment(PairingModel.self) private var model
    @State private var password = ""
    @FocusState private var isFocused: Bool
    let host: Host
    let fingerprints: Set<HostKeyFingerprint>

    var body: some View {
        StepPage(Text("Enter the password for \(host.name)")) {
            Text(verbatim: "\(host.username)@\(host.address)")
                .textRole(.body)
                .foregroundStyle(.ink)
                .textSelection(.enabled)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($isFocused)
                .submitLabel(.go)
                .onSubmit(pair)
                .fieldBackground()
            Text(
                "The password you use to log in as \(host.username). It's used once, to add this iPhone's key, and then forgotten."
            )
            .textRole(.body)
            .foregroundStyle(.quietText)
        } actions: {
            Button(action: pair) {
                if model.isWorking { ProgressView().tint(.onInk) } else { Text("Pair") }
            }
            .buttonStyle(.wide(.main))
            .disabled(password.isEmpty && !model.isWorking)
        }
        .disabled(model.isWorking)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isWorking)
        .onAppear { isFocused = true }
    }

    private func pair() {
        guard !password.isEmpty else { return }
        model.pair(host, expecting: fingerprints, password: Secret(password))
        password = ""
    }
}

private struct ApprovePage: View {
    let host: Host
    let checkCode: String
    let cancel: () -> Void

    var body: some View {
        StepPage(Text("Allow this iPhone on \(host.name)")) {
            Text("Plugged In on the Mac asks you now. Check that it shows the same code.")
                .textRole(.body)
                .foregroundStyle(.quietText)
            Text(verbatim: checkCode)
                .font(.system(size: 34, weight: .medium, design: .monospaced))
                .foregroundStyle(.ink)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(.quietFill, in: .rect(cornerRadius: 28))
            HStack(spacing: 12) {
                ProgressView()
                Text("Waiting for the Mac. iCloud may need a minute.")
                    .textRole(.status)
                    .foregroundStyle(.quietText)
            }
        } actions: {
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SheetAction("Cancel", systemImage: "xmark", action: cancel)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

private struct DonePage: View {
    @Environment(\.verticalBarEdge) private var edge
    @Environment(AppModel.self) private var app
    let host: Host
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                MachinePicture((app.hosts.first { $0.id == host.id } ?? host).shownMachine)
                    .frame(maxWidth: 330)
                Text(host.name)
                    .textRole(.computerName)
                    .foregroundStyle(.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Ready to use").textRole(.body).foregroundStyle(.quietText)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .toolbar {
            if edge != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", action: close)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if edge == nil {
                Button("Done", action: close)
                    .buttonStyle(.wide(.main))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
        }
        .avoidingVerticalFold()
        .background(.page)
        .navigationBarBackButtonHidden()
    }
}

extension HostKeyFingerprint {
    /// The part after "SHA256:" in groups of four, three on a line, which is easier to compare.
    var grouped: String {
        let text = Array(description.drop { $0 != ":" }.dropFirst())
        let groups = stride(from: 0, to: text.count, by: 4).map { String(text[$0..<min($0 + 4, text.count)]) }
        return stride(from: 0, to: groups.count, by: 3)
            .map { groups[$0..<min($0 + 3, groups.count)].joined(separator: " ") }
            .joined(separator: "\n")
    }
}

extension HostPlatform {
    /// Prints the fingerprints of the two kinds of host key the app accepts.
    fileprivate var fingerprintCommand: String {
        switch self {
        case .macOS, .linux:
            """
            ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
            ssh-keygen -lf /etc/ssh/ssh_host_ecdsa_key.pub
            """
        case .windows:
            """
            ssh-keygen -lf $env:ProgramData\\ssh\\ssh_host_ed25519_key.pub
            ssh-keygen -lf $env:ProgramData\\ssh\\ssh_host_ecdsa_key.pub
            """
        }
    }
}

#if DEBUG
    #Preview {
        let app = AppModel(dependencies: .demo())
        PairingView(app: app).environment(app)
    }
#endif
