import PluggedInCore
import SwiftUI

/// Adds a computer, or pairs one again.
struct PairingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: PairingModel
    /// The computer to pair again.
    private let host: Host?

    init(app: AppModel, host: Host? = nil) {
        self.host = host
        _model = State(initialValue: PairingModel(app: app))
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            PairingStart(isPairingAgain: host != nil)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
                .navigationDestination(for: PairingModel.Step.self, destination: page)
        }
        .environment(model)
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
        case .done(let host): DonePage(host: host) { dismiss() }
        }
    }
}

private struct PairingStart: View {
    let isPairingAgain: Bool

    var body: some View {
        List {
            Section {
                Text("1. Connect the computer and this iPhone to Tailscale.")
                Text("2. Run the setup script on the computer.")
                Text("3. Scan the code it shows.")
            } header: {
                Text(isPairingAgain ? "On the computer" : "Start on the computer you want to add")
            }
            Section {
                NavigationLink("Open the camera", value: PairingModel.Step.scan)
                NavigationLink("Type an address instead", value: PairingModel.Step.type)
            }
        }
        .navigationTitle(isPairingAgain ? "Pair again" : "Add computer")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ScanPage: View {
    @Environment(PairingModel.self) private var model
    @State private var isReady: Bool?

    var body: some View {
        Group {
            switch isReady {
            case true: CodeScanner(found: model.scanned).ignoresSafeArea(edges: .bottom)
            case false:
                ContentUnavailableView(
                    "The camera isn't available",
                    systemImage: "camera",
                    description: Text("Allow the camera in Settings, or go back and type an address.")
                )
            default: ProgressView()
            }
        }
        .navigationTitle("Scan the code")
        .navigationBarTitleDisplayMode(.inline)
        .task { isReady = await CodeScanner.isReady() }
    }
}

private struct AddressPage: View {
    @Environment(PairingModel.self) private var model
    @State private var draft: HostDraft

    init(host: Host?) {
        _draft = State(initialValue: host.map(HostDraft.init) ?? HostDraft())
    }

    var body: some View {
        Form { HostFields(draft: $draft) }
            .disabled(model.isWorking)
            .navigationTitle("Address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if model.isWorking {
                        ProgressView()
                    } else {
                        Button("Next") { if let host = draft.host { model.check(host) } }
                            .disabled(draft.host == nil)
                    }
                }
            }
    }
}

private struct ComparePage: View {
    @Environment(PairingModel.self) private var model
    let host: Host
    let fingerprint: HostKeyFingerprint

    var body: some View {
        List {
            Section {
                Text(verbatim: fingerprint.description)
                    .font(.title3.monospaced())
                    .textSelection(.enabled)
            } header: {
                Text("\(host.name) shows this fingerprint")
            } footer: {
                Text("Run these commands on the computer and look for the same text. It must match exactly.")
            }
            Section {
                Text(verbatim: host.platform.fingerprintCommand)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            Section {
                Button("Same on both") { model.confirm(fingerprint, of: host) }
                Button("It's different", role: .destructive, action: model.reject)
            }
        }
        .navigationTitle("Compare")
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
        Form {
            Section {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($isFocused)
                    .submitLabel(.go)
                    .onSubmit(pair)
            } header: {
                Text("Password of \(host.username) on \(host.name)")
            } footer: {
                Text("It's used once to add this iPhone's key and then forgotten.")
            }
            Section {
                Button(action: pair) {
                    if model.isWorking { ProgressView() } else { Text("Pair") }
                }
                .disabled(password.isEmpty)
            }
        }
        .disabled(model.isWorking)
        .navigationTitle("Password")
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

private struct DonePage: View {
    let host: Host
    let close: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(host.name, systemImage: "checkmark.circle")
        } description: {
            Text("Ready to use")
        } actions: {
            Button("Done", action: close).buttonStyle(.borderedProminent)
        }
        .navigationBarBackButtonHidden()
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
        PairingView(app: AppModel(dependencies: .demo()))
    }
#endif
