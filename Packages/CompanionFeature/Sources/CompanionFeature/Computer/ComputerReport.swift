import PluggedInCore

import struct PluggedInCore.Host

/// What an iPhone needs to know about this Mac, and what is still in the way.
public struct ComputerReport: Equatable, Sendable {
    public enum Tailscale: Equatable, Sendable {
        case missing
        case disconnected
        case connected(HostAddress)
    }

    public var name: String
    public var username: String
    public var machine: MachineKind?
    public var tailscale: Tailscale
    public var isRemoteLoginOn: Bool
    /// Remote Login can be limited to some accounts.
    public var mayLogIn: Bool
    public var isScreenSharingOn: Bool
    /// It answers in place of Screen Sharing and refuses accounts without permissions of its own.
    public var isRemoteManagementOn: Bool
    public var fingerprints: Set<HostKeyFingerprint>
    /// `nil` when this Mac doesn't wake for the network.
    public var wakeAddress: MACAddress?

    /// `nil` while something an iPhone needs is missing. Screen sharing isn't: the rest works without it.
    func code(id: Host.ID) -> PairingCode? {
        guard case .connected(let address) = tailscale, isRemoteLoginOn, mayLogIn, !fingerprints.isEmpty
        else { return nil }
        return PairingCode(
            host: Host(
                id: id,
                name: name,
                address: address,
                username: username,
                platform: .macOS,
                screen: isScreenSharingOn ? .vnc(port: .vnc) : nil,
                wake: wakeAddress.map { WakeSettings(macAddress: $0) }
            ),
            fingerprints: fingerprints
        )
    }
}

public protocol ComputerInspecting: Sendable {
    func report() async -> ComputerReport
}
