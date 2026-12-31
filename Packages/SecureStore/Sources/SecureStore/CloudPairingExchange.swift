import Foundation
import PluggedInCore

/// Carries pairing through iCloud Keychain, which encrypts it end to end between the owner's devices.
public struct CloudPairingExchange: PairingExchange {
    private let computerEntries: any SharedKeychainStoring
    private let requestEntries: any SharedKeychainStoring

    /// - Parameter group: The keychain access group that the iPhone app and the Mac app have in common, with the
    ///   team's prefix.
    public init(group: String) {
        self.init(
            computers: SharedKeychain(service: "shared-computers", group: group),
            requests: SharedKeychain(service: "pairing-requests", group: group)
        )
    }

    init(computers: any SharedKeychainStoring, requests: any SharedKeychainStoring) {
        computerEntries = computers
        requestEntries = requests
    }

    public func computers() throws -> [SharedComputer] {
        try computerEntries.entries()
            .compactMap { SharedComputer(id: $0.key, encoded: $0.value) }
            .sorted { ($0.code.host.name, $0.id.uuidString) < ($1.code.host.name, $1.id.uuidString) }
    }

    public func share(_ computer: SharedComputer) throws {
        let data = try computer.encoded()
        guard try computerEntries.entries()[computer.id.uuidString] != data else { return }
        try computerEntries.set(data, for: computer.id.uuidString)
    }

    public func stopSharing(_ id: SharedComputer.ID) throws {
        try computerEntries.remove(id.uuidString)
    }

    public func requests() throws -> [PairingRequest] {
        try requestEntries.entries()
            .compactMap { PairingRequest(fingerprint: $0.key, encoded: $0.value) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func send(_ request: PairingRequest) throws {
        try requestEntries.set(request.encoded(), for: request.key.fingerprint)
    }

    public func withdrawRequest(of key: DevicePublicKey) throws {
        try requestEntries.remove(key.fingerprint)
    }
}
