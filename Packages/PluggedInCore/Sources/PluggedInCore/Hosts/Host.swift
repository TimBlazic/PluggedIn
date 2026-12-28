import Foundation

/// A computer the owner added to the app.
///
/// A host holds only what is needed to find the computer. Keys and passwords live in ``CredentialStore``
/// and ``HostTrustStore``, looked up by ``id``.
public struct Host: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = UUID

    public let id: ID
    public var name: String
    public var address: HostAddress
    public var port: NetworkPort
    public var username: String
    public var platform: HostPlatform
    /// What setup found out, or `nil` if the computer didn't say. Use ``shownMachine`` to show one.
    public var machine: MachineKind?
    /// The picture the owner chose instead.
    public var chosenMachine: MachineKind?
    /// `nil` when the owner did not set up screen sharing on this computer.
    public var screen: ScreenMethod?
    /// `nil` when the computer can't be woken over the network.
    public var wake: WakeSettings?
    /// What a computer that was added through iCloud last said about itself. `nil` for every other one.
    public var shared: SharedDetails?

    public init(
        id: ID = ID(),
        name: String,
        address: HostAddress,
        port: NetworkPort = .ssh,
        username: String,
        platform: HostPlatform,
        machine: MachineKind? = nil,
        chosenMachine: MachineKind? = nil,
        screen: ScreenMethod? = nil,
        wake: WakeSettings? = nil,
        shared: SharedDetails? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.port = port
        self.username = username
        self.platform = platform
        self.machine = machine
        self.chosenMachine = chosenMachine
        self.screen = screen
        self.wake = wake
        self.shared = shared
    }
}

public enum HostPlatform: String, Codable, CaseIterable, Sendable {
    case macOS = "macos"
    case windows
    case linux
}

/// How the computer shares its screen. The port is the one it listens on locally, reached through SSH.
public enum ScreenMethod: Hashable, Codable, Sendable {
    case vnc(port: NetworkPort)
    case rdp(port: NetworkPort)

    public var port: NetworkPort {
        switch self {
        case .vnc(let port), .rdp(let port): port
        }
    }
}

public struct WakeSettings: Hashable, Codable, Sendable {
    public var macAddress: MACAddress
    /// The paired computer on the same network that sends the wake signal.
    public var helper: Host.ID?

    public init(macAddress: MACAddress, helper: Host.ID? = nil) {
        self.macAddress = macAddress
        self.helper = helper
    }
}
