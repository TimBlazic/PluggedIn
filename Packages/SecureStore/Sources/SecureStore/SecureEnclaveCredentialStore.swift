import PluggedInCore

/// Doesn't create or store anything yet.
public struct SecureEnclaveCredentialStore: CredentialStore {
    public init() {}

    public func signingKey() async throws -> DeviceSigningKey { throw NotAvailableError() }
    public func screenCredential(for host: Host.ID) async throws -> ScreenCredential? { nil }

    public func setScreenCredential(_ credential: ScreenCredential, for host: Host.ID) async throws {
        throw NotAvailableError()
    }

    public func removeCredentials(for host: Host.ID) async throws {}
}
