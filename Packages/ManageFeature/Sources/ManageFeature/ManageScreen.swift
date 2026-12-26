import PluggedInCore
import SwiftUI

/// The computer's health, processes, files and power.
public struct ManageScreen: View {
    private let host: Host
    private let connector: any HostConnecting

    public init(host: Host, connector: any HostConnecting) {
        self.host = host
        self.connector = connector
    }

    public var body: some View {
        ContentUnavailableView("Managing isn't ready yet", systemImage: "gauge")
            .navigationTitle(host.name)
    }
}

#if DEBUG
    #Preview {
        ManageScreen(host: Host.samples[0], connector: FakeHostConnector())
    }
#endif
