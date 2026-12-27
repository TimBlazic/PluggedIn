import Foundation
import PluggedInCore
import Testing

@testable import SecureStore

struct KeychainTrustStoreTests {
    private let keychain = InMemoryKeychain()
    private let host = UUID()
    private let key = HostKey(wireFormat: Data("key".utf8))
    private let other = HostKey(wireFormat: Data("other".utf8))

    @Test func refusesAComputerThatWasNeverPaired() async throws {
        let store = KeychainTrustStore(keychain: keychain)
        #expect(try await !store.isPaired(host))
        await #expect(throws: HostTrustError.unknownHost(presented: key.fingerprint)) {
            try await store.verify(key, for: host)
        }
    }

    @Test func remembersPinsBetweenLaunches() async throws {
        try await KeychainTrustStore(keychain: keychain).pin([key.fingerprint, other.fingerprint], for: host)
        let store = KeychainTrustStore(keychain: keychain)
        #expect(try await store.isPaired(host))
        try await store.verify(key, for: host)
        try await store.verify(other, for: host)
    }

    @Test func refusesAChangedKey() async throws {
        let store = KeychainTrustStore(keychain: keychain)
        try await store.pin([key.fingerprint], for: host)
        await #expect(throws: HostTrustError.keyChanged(presented: other.fingerprint)) {
            try await store.verify(other, for: host)
        }
    }

    @Test func pairingAgainReplacesEveryPin() async throws {
        let store = KeychainTrustStore(keychain: keychain)
        try await store.pin([key.fingerprint], for: host)
        try await store.pin([other.fingerprint], for: host)
        await #expect(throws: HostTrustError.self) { try await store.verify(key, for: host) }
    }

    @Test func forgetsOnlyTheGivenComputer() async throws {
        let store = KeychainTrustStore(keychain: keychain)
        let neighbor = UUID()
        try await store.pin([key.fingerprint], for: host)
        try await store.pin([key.fingerprint], for: neighbor)
        try await store.removePins(for: host)
        #expect(try await !store.isPaired(host))
        try await store.verify(key, for: neighbor)
    }

    @Test(arguments: ["", "{}", #"["SHA256:short"]"#])
    func refusesDamagedPins(_ stored: String) async throws {
        try keychain.set(Data(stored.utf8), for: host.uuidString, protection: .whileUnlocked)
        let store = KeychainTrustStore(keychain: keychain)
        await #expect(throws: KeychainError.damaged) { try await store.verify(key, for: host) }
    }

    @Test func pinningNothingTrustsNothing() async throws {
        let store = KeychainTrustStore(keychain: keychain)
        try await store.pin([], for: host)
        await #expect(throws: HostTrustError.self) { try await store.verify(key, for: host) }
    }
}
