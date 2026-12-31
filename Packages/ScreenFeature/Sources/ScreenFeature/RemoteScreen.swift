import DesignSystem
import PluggedInCore
import SwiftUI

/// Shows and controls the computer's screen.
public struct RemoteScreen: View {
    @State private var model: RemoteScreenModel
    @Environment(\.scenePhase) private var scenePhase

    /// - Parameter unlockOwner: Asks for Face ID each time the owner unlocks the computer, so it can't be the
    ///   one that keeps the whole app unlocked.
    public init(
        host: Host,
        connector: any HostConnecting,
        credentials: any CredentialStore,
        engines: [any ScreenEngineProviding],
        unlockOwner: any OwnerAuthenticating
    ) {
        _model = State(
            initialValue: RemoteScreenModel(
                host: host,
                connector: connector,
                credentials: credentials,
                engines: engines,
                unlocker: ScreenUnlocker(
                    host: host,
                    connector: connector,
                    credentials: credentials,
                    owner: unlockOwner
                )
            )
        )
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.page)
            .navigationTitle(model.host.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { model.connect() }
            .onDisappear { model.disconnect() }
            .onChange(of: scenePhase) { old, new in
                if new == .background { model.wentToBackground() }
                if new != .background, old == .background { model.returnedToForeground() }
                if new == .active { model.sharePhoneClipboard() }
            }
            .alert(
                "Screen sharing",
                isPresented: Binding {
                    model.notice != nil
                } set: {
                    if !$0 { model.notice = nil }
                },
                presenting: model.notice
            ) { _ in
            } message: { notice in
                Text(notice.text)
            }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .connecting:
            ProgressView("Connecting")
        case .needsCredential(let wasRejected):
            CredentialForm(draft: model.draft, wasRejected: wasRejected) { model.connect(with: $0) }
        case .connected(let controls):
            ConnectedScreen(model: model, controls: controls)
        case .failed(let failure):
            ScreenFailureView(failure: failure) { model.connect() }
        }
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            RemoteScreen(
                host: Host.samples[0],
                connector: FakeHostConnector(),
                credentials: InMemoryCredentialStore(),
                engines: [FakeScreenEngineProvider()],
                unlockOwner: FakeOwnerAuthenticator()
            )
        }
    }
#endif
