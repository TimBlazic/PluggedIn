import Foundation

public protocol CredentialStore: Sendable {
    /// Returns this device's key, creating it on first use.
    ///
    /// Asks for Face ID or the passcode, unless the owner already confirmed since the app was last locked.
    func signingKey() async throws -> DeviceSigningKey

    func screenCredential(for host: Host.ID) async throws -> ScreenCredential?
    func setScreenCredential(_ credential: ScreenCredential, for host: Host.ID) async throws
    func removeCredentials(for host: Host.ID) async throws
}

/// The login for a computer's screen sharing, which is separate from its SSH login.
public struct ScreenCredential: Hashable, Sendable {
    /// `nil` for VNC servers that ask only for a password.
    public var username: String?
    /// The Windows domain, for RDP.
    public var domain: String?
    public var password: Secret

    public init(username: String? = nil, domain: String? = nil, password: Secret) {
        self.username = username
        self.domain = domain
        self.password = password
    }
}

/// Confirms that the person holding the phone is its owner, with Face ID or the passcode.
public protocol OwnerAuthenticating: Sendable {
    /// - Parameter reason: Shown in the system prompt.
    /// - Throws: ``OwnerAuthenticationError``
    func authenticate(reason: String) async throws

    /// Makes the next use of a key or password ask again.
    func lock()
}

public enum OwnerAuthenticationError: Error, Equatable, Sendable {
    case cancelled
    case failed
    /// The device has no passcode, so nothing can protect the app.
    case unavailable
}
