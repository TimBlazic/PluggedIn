import PluggedInCore

/// Turns everyone away until Face ID support is built.
public struct DeviceOwnerAuthenticator: OwnerAuthenticating {
    public init() {}

    public func authenticate(reason: String) async throws {
        throw OwnerAuthenticationError.unavailable
    }
}
