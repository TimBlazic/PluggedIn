import Foundation
import LocalAuthentication
import Security

/// How an item in the Keychain is protected. No item ever leaves this device or reaches a backup.
enum KeychainProtection {
    /// Readable while the device is unlocked.
    case whileUnlocked
    /// Readable while the device is unlocked. Deleted by iOS when the owner turns off the passcode.
    case whilePasscodeIsSet
    /// Like ``whilePasscodeIsSet``, and every read needs Face ID or the passcode.
    case ownerPresent
}

protocol KeychainStoring: Sendable {
    func contains(_ account: String) throws(KeychainError) -> Bool
    /// - Parameter context: Needed to read an item protected with ``KeychainProtection/ownerPresent``.
    func data(for account: String, context: LAContext?) throws(KeychainError) -> Data?
    func set(_ data: Data, for account: String, protection: KeychainProtection) throws(KeychainError)
    func remove(_ account: String) throws(KeychainError)
}

public enum KeychainError: Error, Equatable, Sendable {
    /// The stored data isn't in the expected form.
    case damaged
    case failed(OSStatus)
}

/// The app's Keychain items of one kind, which share a service name.
struct Keychain: KeychainStoring {
    private let service: String

    init(service: String) {
        self.service = service
    }

    func contains(_ account: String) throws(KeychainError) -> Bool {
        var query = item(account)
        query[kSecReturnAttributes] = true
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        try check(status)
        return true
    }

    func data(for account: String, context: LAContext?) throws(KeychainError) -> Data? {
        var query = item(account)
        query[kSecReturnData] = true
        if let context { query[kSecUseAuthenticationContext] = context }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw .damaged }
        return data
    }

    func set(_ data: Data, for account: String, protection: KeychainProtection) throws(KeychainError) {
        // Updating a protected item would ask for Face ID, and an update can't change the protection.
        try remove(account)
        var attributes = item(account)
        attributes[kSecValueData] = data
        switch protection {
        case .whileUnlocked:
            attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .whilePasscodeIsSet:
            attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        case .ownerPresent:
            attributes[kSecAttrAccessControl] = try ownerPresentAccess()
        }
        try check(SecItemAdd(attributes as CFDictionary, nil))
    }

    func remove(_ account: String) throws(KeychainError) {
        let status = SecItemDelete(item(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    private func check(_ status: OSStatus) throws(KeychainError) {
        guard status == errSecSuccess else { throw .failed(status) }
    }
}

/// Access that needs Face ID or the passcode, on this device only.
///
/// - Parameter flags: Added to the owner's presence, such as `.privateKeyUsage` for a Secure Enclave key.
func ownerPresentAccess(
    _ flags: SecAccessControlCreateFlags = []
) throws(KeychainError) -> SecAccessControl {
    guard
        let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            flags.union(.userPresence),
            nil
        )
    else { throw .failed(errSecParam) }
    return access
}
