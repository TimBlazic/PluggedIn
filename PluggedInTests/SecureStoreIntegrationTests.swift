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

    @Test func sharedEntriesNeedOnlyTheSharedGroup() throws {
        let exchange = CloudPairingExchange(group: Bundle.main.sharedKeychainGroup)
        var computer = SharedComputer.sample
        computer.code.host = Host(
            name: "Test",
            address: computer.code.host.address,
            username: "test",
            platform: .macOS
        )
        defer { try? exchange.stopSharing(computer.id) }
        try exchange.share(computer)
        computer.answers[UUID()] = .declined
        try exchange.share(computer)
        #expect(try exchange.computers().filter { $0.id == computer.id } == [computer])

        let request = PairingRequest(
            computer: computer.id,
            deviceName: "iPhone",
            key: DevicePublicKey(P256.Signing.PrivateKey().publicKey)
        )
        try exchange.send(request)
        #expect(try exchange.requests().contains(request))
        try exchange.withdrawRequest(of: request.key)
        #expect(try !exchange.requests().contains(request))
        try exchange.stopSharing(computer.id)
        #expect(try !exchange.computers().contains { $0.id == computer.id })
    }
}
