import Foundation
import PluggedInCore

// Foundation has a `Host` of its own on macOS.
import struct PluggedInCore.Host

/// Keeps the pinned identities of paired computers in the Keychain.
public actor KeychainTrustStore: HostTrustStore {
    private let keychain: any KeychainStoring

    public init() {
        self.init(keychain: Keychain(service: "known-computers"))
    }

    init(keychain: any KeychainStoring) {
        self.keychain = keychain
    }

    public func verify(_ key: HostKey, for host: Host.ID) throws {
        guard let pins = try pins(for: host) else {
            throw HostTrustError.unknownHost(presented: key.fingerprint)
        }
        guard pins.contains(key.fingerprint) else {
            throw HostTrustError.keyChanged(presented: key.fingerprint)
        }
    }

    public func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) throws {
        let data = try JSONEncoder().encode(fingerprints.map(\.description).sorted())
        try keychain.set(data, for: host.uuidString, protection: .whileUnlocked)
    }

    public func isPaired(_ host: Host.ID) throws -> Bool {
        try keychain.contains(host.uuidString)
    }

    public func removePins(for host: Host.ID) throws {
        try keychain.remove(host.uuidString)
    }

    private func pins(for host: Host.ID) throws -> Set<HostKeyFingerprint>? {
        guard let data = try keychain.data(for: host.uuidString, context: nil) else { return nil }
        guard let texts = try? JSONDecoder().decode([String].self, from: data) else {
            throw KeychainError.damaged
        }
        let pins = texts.compactMap(HostKeyFingerprint.init)
        guard pins.count == texts.count else { throw KeychainError.damaged }
        return Set(pins)
    }
}
