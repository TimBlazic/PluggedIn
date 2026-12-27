import CryptoKit
import Foundation
import LocalAuthentication
import PluggedInCore
import Synchronization
import Testing

@testable import SecureStore

struct SecureEnclaveCredentialStoreTests {
    private let keys = InMemoryKeychain()
    private let passwords = InMemoryKeychain()
    private let host = UUID()

    private func store(
        evaluate: @escaping DeviceOwnerAuthenticator.Evaluation = { _, _ in }
    ) -> SecureEnclaveCredentialStore {
        SecureEnclaveCredentialStore(
            owner: DeviceOwnerAuthenticator(evaluate: evaluate),
            keys: keys,
            passwords: passwords
        )
    }

    @Test func savesAWholeCredentialBehindTheOwner() async throws {
        let credential = ScreenCredential(username: "ana", domain: "CORP", password: Secret("pässword"))
        try await store().setScreenCredential(credential, for: host)
        #expect(passwords.protection(of: host.uuidString) == .ownerPresent)
        #expect(try await store().screenCredential(for: host) == credential)
    }

    @Test func doesNotAskWhenThereIsNoPassword() async throws {
        let store = store { _, _ in Issue.record("Asked for Face ID without a reason") }
        #expect(try await store.screenCredential(for: host) == nil)
    }

    @Test func keepsThePasswordFromAnyoneElse() async throws {
        try await store().setScreenCredential(ScreenCredential(password: Secret("x")), for: host)
        let refused = store { _, _ in throw LAError(.userCancel) }
        await #expect(throws: OwnerAuthenticationError.cancelled) {
            try await refused.screenCredential(for: host)
        }
        await #expect(throws: OwnerAuthenticationError.cancelled) { try await refused.signingKey() }
        #expect(try !keys.contains("login"))
    }

    @Test func forgetsPasswords() async throws {
        let store = store()
        try await store.setScreenCredential(ScreenCredential(password: Secret("x")), for: host)
        try await store.removeCredentials(for: host)
        #expect(try await store.screenCredential(for: host) == nil)
    }
}
