import CryptoKit
import Foundation

/// The public key a computer presents when an SSH connection starts.
public struct HostKey: Hashable, Sendable {
    /// The key in SSH wire format: the part that is base64 encoded in a `known_hosts` file.
    public let wireFormat: Data

    public init(wireFormat: Data) {
        self.wireFormat = wireFormat
    }

    public var fingerprint: HostKeyFingerprint {
        HostKeyFingerprint(digest: SHA256.hash(data: wireFormat))
    }
}

/// A SHA-256 host key fingerprint, written the way OpenSSH prints it: `SHA256:` and unpadded base64.
public struct HostKeyFingerprint: Hashable, Sendable, CustomStringConvertible {
    private static let prefix = "SHA256:"

    private let digest: Data

    init(digest: SHA256.Digest) {
        self.digest = Data(digest)
    }

    public init?(_ text: String) {
        guard text.hasPrefix(Self.prefix) else { return nil }
        let base64 = text.dropFirst(Self.prefix.count)
        guard base64.count == 43, let digest = Data(base64Encoded: base64 + "="),
            digest.count == SHA256.byteCount
        else { return nil }
        self.digest = digest
    }

    public var description: String {
        Self.prefix + digest.base64EncodedString().dropLast()
    }
}
