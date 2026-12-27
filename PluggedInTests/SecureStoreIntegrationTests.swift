import CryptoKit
import Foundation
import PluggedInCore
import SecureStore
import Testing

/// Runs inside the app, because only an app may use the Keychain.
struct SecureStoreIntegrationTests {
    @Test func theKeychainKeepsAndForgetsPins() async throws {
        let host = UUID()
        let key = HostKey(wireFormat: Data("key".utf8))
        let store = KeychainTrustStore()
        #expect(try await !store.isPaired(host))
        try await store.pin([key.fingerprint], for: host)
        try await store.pin([key.fingerprint], for: host)
        #expect(try await store.isPaired(host))
        try await KeychainTrustStore().verify(key, for: host)
        try await store.removePins(for: host)
        #expect(try await !store.isPaired(host))
    }
}
