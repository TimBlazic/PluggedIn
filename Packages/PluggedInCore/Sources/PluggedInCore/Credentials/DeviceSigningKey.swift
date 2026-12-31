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

public struct DevicePublicKey: Hashable, Sendable {
    /// The point on the curve in X9.63 form, always uncompressed.
    public let x963Representation: Data

    private static let type = "ecdsa-sha2-nistp256"
    /// The setup scripts' undo removes the lines whose label starts with this, so don't change it here alone.
    private static let labelPrefix = "pluggedin-"

    public init(_ key: P256.Signing.PublicKey) {
        x963Representation = key.x963Representation
    }

    /// Returns `nil` unless the bytes are a valid P-256 key.
    public init?(x963Representation: Data) {
        guard let key = try? P256.Signing.PublicKey(x963Representation: x963Representation) else {
            return nil
        }
        self.init(key)
    }

    /// The type and the key as they start a line in `authorized_keys`, without a label.
    public var authorizedKey: String { "\(Self.type) \(wireFormat.base64EncodedString())" }

    /// One pattern for the Mac app, grep -E and PowerShell. OpenSSH allows one options field
    /// before the key. Its quoted values can contain spaces and escaped quotes. A backslash
    /// escapes nothing but a quote, so the last one before a quote always belongs to it.
    public var authorizedKeyPattern: String {
        let quoted = #""([^"\\]|\\+[^\\])*""#
        let options = "(([^ \t\"#]|\(quoted))+[ \t]+)?"
        let blob = wireFormat.base64EncodedString().replacing("+", with: "[+]")
        return "^[ \t]*\(options)\(Self.type)[ \t]+\(blob)([ \t\r]|$)"
    }

    public var fingerprint: String { HostKey(wireFormat: wireFormat).fingerprint.description }

    /// Eight characters the owner compares on two screens. They leave out letters that look like numbers.
    public var checkCode: String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let bits = SHA256.hash(data: wireFormat).prefix(5).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let characters = (0..<8).map { alphabet[Int(bits >> (35 - 5 * $0) & 31)] }
        return String(characters.prefix(4)) + " " + String(characters.suffix(4))
    }

    private var wireFormat: Data {
        [Data(Self.type.utf8), Data("nistp256".utf8), x963Representation]
            .reduce(into: Data()) { data, field in
                withUnsafeBytes(of: UInt32(field.count).bigEndian) { data.append(contentsOf: $0) }
                data.append(field)
            }
    }

    /// The line that lets a device log in, labeled so that the setup scripts' undo finds it.
    public func authorizedKeysLine(deviceName: String) -> String {
        authorizedKeysLine(label: Self.labelPrefix + deviceName.prefix(64))
    }

    /// The line to add to a computer's `authorized_keys` file.
    ///
    /// - Parameter label: Names the device so the owner can find and remove the line later. Anything other
    ///   than letters, digits, `-`, `_` and `.` becomes `-`, so a label can't add a second line.
    public func authorizedKeysLine(label: String) -> String {
        let safeLabel = String(
            label.map { character in
                character.isASCII && (character.isLetter || character.isNumber || "-_.".contains(character))
                    ? character : "-"
            }
        )
        return "\(authorizedKey) \(safeLabel)"
    }
}
