import Foundation
import Security

protocol SharedKeychainStoring: Sendable {
    /// Every entry by its account name.
    func entries() throws(KeychainError) -> [String: Data]
    func set(_ data: Data, for account: String) throws(KeychainError)
    func remove(_ account: String) throws(KeychainError)
}

/// Items of one kind in iCloud Keychain, which only this team's apps on the owner's devices can read.
///
/// If iCloud Keychain is off, everything here still succeeds, but the items stay on this device. The system
/// offers no way to tell.
struct SharedKeychain: SharedKeychainStoring {
    private let service: String
    private let group: String

    init(service: String, group: String) {
        self.service = service
        self.group = group
    }

    func entries() throws(KeychainError) -> [String: Data] {
        var query = items
        query[kSecMatchLimit] = kSecMatchLimitAll
        query[kSecReturnAttributes] = true
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [:] }
        guard status == errSecSuccess else { throw .failed(status) }
        guard let rows = result as? [[CFString: Any]] else { throw .damaged }
        var entries: [String: Data] = [:]
        for row in rows {
            if let account = row[kSecAttrAccount] as? String, let data = row[kSecValueData] as? Data {
                entries[account] = data
            }
        }
        return entries
    }

    /// Updates in place, so other devices never see the entry disappear.
    func set(_ data: Data, for account: String) throws(KeychainError) {
        let status = update(data, for: account)
        guard status == errSecItemNotFound else { return try check(status) }
        var attributes = item(account)
        attributes[kSecValueData] = data
        attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        let added = SecItemAdd(attributes as CFDictionary, nil)
        // The entry may have arrived from iCloud in between.
        try check(added == errSecDuplicateItem ? update(data, for: account) : added)
    }

    func remove(_ account: String) throws(KeychainError) {
        let status = SecItemDelete(item(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func update(_ data: Data, for account: String) -> OSStatus {
        SecItemUpdate(item(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
    }

    private var items: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccessGroup: group,
            kSecAttrSynchronizable: true,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    private func item(_ account: String) -> [CFString: Any] {
        items.merging([kSecAttrAccount: account]) { $1 }
    }

    private func check(_ status: OSStatus) throws(KeychainError) {
        guard status == errSecSuccess else { throw .failed(status) }
    }
}
