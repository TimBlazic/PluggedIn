/// Turns an added computer into a paired one.
public protocol HostPairing: Sendable {
    /// Reads the key the computer presents, then disconnects without offering any credential.
    ///
    /// Used when there is no pairing code, so the owner can compare the fingerprint by eye.
    func hostKey(of host: Host) async throws -> HostKey

    /// Installs this device's public key on the computer and pins the computer's identity.
    ///
    /// The password is sent only if the presented key matches one of `fingerprints`. It is used once and
    /// never stored. Nothing is pinned unless a login with the new key succeeds.
    func pair(
        _ host: Host,
        expecting fingerprints: Set<HostKeyFingerprint>,
        password: Secret
    ) async throws

    /// Pins the identity of a computer that already accepts this device's key, because its owner allowed it there.
    ///
    /// The key is offered only if the presented key matches one of `fingerprints`. Nothing is pinned unless the
    /// login succeeds.
    func pair(_ host: Host, expecting fingerprints: Set<HostKeyFingerprint>) async throws
}
