import PluggedInCore

/// Doesn't open connections yet.
public struct SSHConnector: HostConnecting, HostPairing {
    private let trust: any HostTrustStore
    private let credentials: any CredentialStore

    public init(trust: any HostTrustStore, credentials: any CredentialStore) {
        self.trust = trust
        self.credentials = credentials
    }

    public func connect(to host: Host) async throws -> any HostSession { throw NotAvailableError() }
    public func hostKey(of host: Host) async throws -> HostKey { throw NotAvailableError() }

    public func pair(
        _ host: Host,
        expecting fingerprints: Set<HostKeyFingerprint>,
        password: Secret
    ) async throws {
        throw NotAvailableError()
    }
}
