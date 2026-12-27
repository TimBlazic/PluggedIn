import CryptoKit
import Foundation
import LocalAuthentication
import PluggedInCore

// Foundation has a `Host` of its own on macOS.
import struct PluggedInCore.Host

/// Keeps this device's key in the Secure Enclave and screen passwords in the Keychain, both behind Face ID
/// or the passcode.
public actor SecureEnclaveCredentialStore: CredentialStore {
    private struct SavedCredential: Codable {
        var username: String?
        var domain: String?
        var password: Data
    }

    private static let keyAccount = "login"

    private let owner: DeviceOwnerAuthenticator
    private let keys: any KeychainStoring
    private let passwords: any KeychainStoring

    /// - Parameter owner: The authenticator that also unlocks the app, so the owner is asked once.
    public init(owner: DeviceOwnerAuthenticator) {
        self.init(
            owner: owner,
            keys: Keychain(service: "device-key"),
            passwords: Keychain(service: "screen-passwords")
        )
    }

    init(owner: DeviceOwnerAuthenticator, keys: any KeychainStoring, passwords: any KeychainStoring) {
        self.owner = owner
        self.keys = keys
        self.passwords = passwords
    }

    public func signingKey() async throws -> DeviceSigningKey {
        let context = try await owner.confirmedContext(reason: "Log in to your computer")
        #if DEBUG && targetEnvironment(simulator)
            return try simulatorKey()
        #else
            return try enclaveKey(context: context)
        #endif
    }

    /// Runs without suspending, so two callers can't each create a key.
    private func enclaveKey(context: OwnerContext) throws -> DeviceSigningKey {
        if let saved = try keys.data(for: Self.keyAccount, context: nil) {
            let key = try SecureEnclave.P256.Signing.PrivateKey(
                dataRepresentation: saved,
                authenticationContext: context.system
            )
            return .secureEnclave(key)
        }
        let key = try SecureEnclave.P256.Signing.PrivateKey(
            accessControl: ownerPresentAccess(.privateKeyUsage),
            authenticationContext: context.system
        )
        // This isn't the key itself, only a form that the Secure Enclave of this device can use.
        try keys.set(key.dataRepresentation, for: Self.keyAccount, protection: .whilePasscodeIsSet)
        return .secureEnclave(key)
    }

    #if DEBUG && targetEnvironment(simulator)
        /// The simulator can't protect a Secure Enclave key with Face ID.
        private func simulatorKey() throws -> DeviceSigningKey {
            if let saved = try keys.data(for: Self.keyAccount, context: nil) {
                return .software(try P256.Signing.PrivateKey(rawRepresentation: saved))
            }
            let key = P256.Signing.PrivateKey()
            try keys.set(key.rawRepresentation, for: Self.keyAccount, protection: .whilePasscodeIsSet)
            return .software(key)
        }
    #endif

    public func screenCredential(for host: Host.ID) async throws -> ScreenCredential? {
        guard try passwords.contains(host.uuidString) else { return nil }
        let context = try await owner.confirmedContext(reason: "Use the saved screen password")
        guard let data = try passwords.data(for: host.uuidString, context: context.system) else { return nil }
        guard let saved = try? JSONDecoder().decode(SavedCredential.self, from: data) else {
            throw KeychainError.damaged
        }
        return ScreenCredential(
            username: saved.username,
            domain: saved.domain,
            password: Secret(saved.password)
        )
    }

    public func setScreenCredential(_ credential: ScreenCredential, for host: Host.ID) throws {
        let saved = SavedCredential(
            username: credential.username,
            domain: credential.domain,
            password: credential.password.reveal()
        )
        try passwords.set(JSONEncoder().encode(saved), for: host.uuidString, protection: .ownerPresent)
    }

    public func removeCredentials(for host: Host.ID) throws {
        try passwords.remove(host.uuidString)
    }
}
