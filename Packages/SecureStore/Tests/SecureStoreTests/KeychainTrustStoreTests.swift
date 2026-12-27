import Foundation
import PluggedInCore
import SecureStore
import Testing

struct KeychainTrustStoreTests {
    @Test func refusesAComputerThatWasNeverPaired() async throws {
        let store = KeychainTrustStore()
        let host = UUID()
        let key = HostKey(wireFormat: Data("key".utf8))
        #expect(try await !store.isPaired(host))
        await #expect(throws: HostTrustError.unknownHost(presented: key.fingerprint)) {
            try await store.verify(key, for: host)
        }
    }
}
