import Foundation

/// Remembers which host keys belong to each paired computer.
///
/// Fingerprints are pinned instead of whole keys, because that is what a pairing code carries. A computer
/// usually has one key per algorithm, and any of them may be presented later.
public protocol HostTrustStore: Sendable {
    /// Returns only when the key is pinned for this host.
    ///
    /// - Throws: ``HostTrustError``. A connection must stop before it offers any credential.
    func verify(_ key: HostKey, for host: Host.ID) async throws

    /// Replaces every pin for this host. Call it only from pairing, after the owner confirmed the identity.
    func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) async throws

    func isPaired(_ host: Host.ID) async throws -> Bool
    func removePins(for host: Host.ID) async throws
}

public enum HostTrustError: Error, Equatable, Sendable {
    case unknownHost(presented: HostKeyFingerprint)
    case keyChanged(presented: HostKeyFingerprint)
}
