import PluggedInCore

/// Doesn't store anything yet, so every computer is unknown and no connection can pass its host check.
public struct KeychainTrustStore: HostTrustStore {
    public init() {}

    public func verify(_ key: HostKey, for host: Host.ID) async throws {
        throw HostTrustError.unknownHost(presented: key.fingerprint)
    }

    public func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) async throws {
        throw NotAvailableError()
    }

    public func isPaired(_ host: Host.ID) async throws -> Bool { false }
    public func removePins(for host: Host.ID) async throws {}
}
