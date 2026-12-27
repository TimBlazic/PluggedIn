import Foundation
import LocalAuthentication
import Synchronization

@testable import SecureStore

final class InMemoryKeychain: KeychainStoring {
    private let items = Mutex<[String: (data: Data, protection: KeychainProtection)]>([:])

    func protection(of account: String) -> KeychainProtection? {
        items.withLock { $0[account]?.protection }
    }

    func contains(_ account: String) throws(KeychainError) -> Bool {
        items.withLock { $0[account] != nil }
    }

    func data(for account: String, context: LAContext?) throws(KeychainError) -> Data? {
        let item = items.withLock { $0[account] }
        if item?.protection == .ownerPresent, context == nil {
            throw .failed(errSecInteractionNotAllowed)
        }
        return item?.data
    }

    func set(_ data: Data, for account: String, protection: KeychainProtection) throws(KeychainError) {
        items.withLock { $0[account] = (data, protection) }
    }

    func remove(_ account: String) throws(KeychainError) {
        items.withLock { $0[account] = nil }
    }
}
