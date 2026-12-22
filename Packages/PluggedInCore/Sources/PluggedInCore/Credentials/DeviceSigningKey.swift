import CryptoKit
import Foundation

/// The P-256 key this device logs in with.
public enum DeviceSigningKey: Sendable {
    case secureEnclave(SecureEnclave.P256.Signing.PrivateKey)
    #if DEBUG
        /// For tests and simulators only. Release builds can't create a key outside the Secure Enclave.
        case software(P256.Signing.PrivateKey)
    #endif

    public var publicKey: DevicePublicKey {
        switch self {
        case .secureEnclave(let key): DevicePublicKey(key.publicKey)
        #if DEBUG
            case .software(let key): DevicePublicKey(key.publicKey)
        #endif
        }
    }
}

public struct DevicePublicKey: Sendable {
    private let key: P256.Signing.PublicKey

    public init(_ key: P256.Signing.PublicKey) {
        self.key = key
    }

    /// The line to add to a computer's `authorized_keys` file.
    ///
    /// - Parameter label: Names the device so the owner can find and remove the line later. Anything other
    ///   than letters, digits, `-`, `_` and `.` becomes `-`, so a label can't add a second line.
    public func authorizedKeysLine(label: String) -> String {
        let type = "ecdsa-sha2-nistp256"
        let wireFormat = [Data(type.utf8), Data("nistp256".utf8), key.x963Representation]
            .reduce(into: Data()) { data, field in
                withUnsafeBytes(of: UInt32(field.count).bigEndian) { data.append(contentsOf: $0) }
                data.append(field)
            }
        let safeLabel = String(
            label.map { character in
                character.isASCII && (character.isLetter || character.isNumber || "-_.".contains(character))
                    ? character : "-"
            }
        )
        return "\(type) \(wireFormat.base64EncodedString()) \(safeLabel)"
    }
}
