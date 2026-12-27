import PluggedInCore
import SwiftUI

/// Shows and controls the computer's screen.
public struct RemoteScreen: View {
    private let host: Host
    private let connector: any HostConnecting
    private let credentials: any CredentialStore
    private let engines: [any ScreenEngineProviding]

    public init(
        host: Host,
        connector: any HostConnecting,
        credentials: any CredentialStore,
        engines: [any ScreenEngineProviding]
    ) {
        self.host = host
        self.connector = connector
        self.credentials = credentials
        self.engines = engines
    }

    public var body: some View {
        ContentUnavailableView("Screen sharing isn't ready yet", systemImage: "display")
            .navigationTitle(host.name)
    }
}

#if DEBUG
    #Preview {
        RemoteScreen(
            host: Host.samples[0],
            connector: FakeHostConnector(),
            credentials: InMemoryCredentialStore(),
            engines: [FakeScreenEngineProvider()]
        )
    }
#endif
