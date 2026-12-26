import PluggedInCore
import SwiftUI

/// A shell on the computer.
public struct TerminalScreen: View {
    private let host: Host
    private let connector: any HostConnecting

    public init(host: Host, connector: any HostConnecting) {
        self.host = host
        self.connector = connector
    }

    public var body: some View {
        ContentUnavailableView("The terminal isn't ready yet", systemImage: "terminal")
            .navigationTitle(host.name)
    }
}

#if DEBUG
    #Preview {
        TerminalScreen(host: Host.samples[0], connector: FakeHostConnector())
    }
#endif
