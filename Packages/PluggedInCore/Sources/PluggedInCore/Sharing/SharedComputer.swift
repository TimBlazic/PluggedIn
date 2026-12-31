import Foundation

/// What a Mac tells its owner's iPhones through iCloud Keychain. The format is described in
/// `docs/icloud-pairing.md`.
public struct SharedComputer: Identifiable, Hashable, Sendable {
    public typealias ID = Host.ID

    /// The same as the ``Host/id`` in ``code``.
    public var id: ID { code.host.id }
    /// How to reach the Mac and how to recognize it, the same as in its QR code.
    public var code: PairingCode
    public var machine: MachineKind?
    /// The owner's answers to iPhones that are asking.
    public var answers: [PairingRequest.ID: PairingAnswer]

    public init(
        code: PairingCode,
        machine: MachineKind? = nil,
        answers: [PairingRequest.ID: PairingAnswer] = [:]
    ) {
        self.code = code
        self.machine = machine
        self.answers = answers
    }

    /// The computer to add to the app.
    public var host: Host {
        var host = code.host
        host.machine = machine
        host.shared = SharedDetails(host)
        return host
    }
}

public enum PairingAnswer: String, Codable, Sendable {
    case allowed
    case declined
}

/// The details of a computer that can change later, for example when it gets a new name in Tailscale.
public struct SharedDetails: Hashable, Codable, Sendable {
    /// Older entries used the Mac's ID as the local host ID.
    public var computerID: Host.ID?
    /// Remembers the helper while the Mac doesn't advertise wake, for example on battery power.
    public var wakeHelper: Host.ID?
    public var address: HostAddress
    public var port: NetworkPort
    public var screen: ScreenMethod?
    public var macAddress: MACAddress?

    public init(_ host: Host) {
        computerID = host.id
        address = host.address
        port = host.port
        screen = host.screen
        macAddress = host.wake?.macAddress
    }
}

extension Host {
    /// The local ID stays with saved commands, pins and wake references on this iPhone.
    public var sharedComputerID: Host.ID? { shared.map { $0.computerID ?? id } }

    /// The computer that wakes this one, or did until this one stopped advertising wake.
    public var lastWakeHelper: Host.ID? {
        if let wake { wake.helper } else { shared?.wakeHelper }
    }

    /// This computer with what changed on the Mac since it last told the app about itself.
    ///
    /// Only the fields that changed there are replaced, so what the owner edited stays. The pinned identity isn't
    /// part of this: if it changed too, the app refuses to connect.
    public func following(_ computer: SharedComputer) -> Host {
        guard computer.id == sharedComputerID, let old = shared else { return self }
        var new = SharedDetails(computer.code.host)
        if new.macAddress == nil { new.wakeHelper = lastWakeHelper }
        guard old != new else { return self }
        var host = self
        host.shared = new
        if new.address != old.address { host.address = new.address }
        if new.port != old.port { host.port = new.port }
        if new.screen != old.screen { host.screen = new.screen }
        if new.macAddress != old.macAddress {
            host.wake = new.macAddress.map { WakeSettings(macAddress: $0, helper: lastWakeHelper) }
        }
        return host
    }
}
