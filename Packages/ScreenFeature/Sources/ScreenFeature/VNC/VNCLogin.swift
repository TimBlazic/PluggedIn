import CommonCrypto
import CryptoKit
import Foundation
import PluggedInCore

/// The answers to the two password logins the engine supports.
///
/// Both use weak, dated ciphers that the protocol dictates. What protects the password is the SSH connection
/// around them.
enum VNCLogin {
    /// Classic VNC authentication. The protocol uses only the first eight bytes of the password.
    static func passwordResponse(challenge: [UInt8], password: Secret) throws(RFBError) -> [UInt8] {
        var key = [UInt8](password.reveal().prefix(kCCKeySizeDES))
        key += Array(repeating: 0, count: kCCKeySizeDES - key.count)
        // VNC puts the bits of each key byte in the opposite order from every other use of DES.
        return try encrypt(challenge, key: key.map(\.bitReversed), algorithm: kCCAlgorithmDES)
    }

    /// What a Mac sends to start its account login.
    struct MacChallenge {
        /// In bytes. macOS 27 uses 512.
        static let keyLengths = 128...1024

        var generator: [UInt8]
        var prime: [UInt8]
        var publicKey: [UInt8]
    }

    /// Longer than the standards ask for with an 8192-bit prime. Matching the prime's length would only make
    /// the login slow.
    private static let privateKeyLength = 64

    /// Encrypts the account name and password with a key agreed through Diffie-Hellman, followed by our half
    /// of that agreement.
    static func macResponse(
        to challenge: MacChallenge,
        username: String,
        password: Secret,
        privateKey: [UInt8]? = nil
    ) throws(RFBError) -> [UInt8] {
        let length = challenge.prime.count
        guard MacChallenge.keyLengths.contains(length),
            let group = ModularExponentiation(modulus: challenge.prime),
            isPublicKey(challenge.publicKey, below: challenge.prime)
        else { throw .malformed }

        let privateKey = privateKey ?? randomBytes(privateKeyLength)
        guard let ourPublicKey = group.power(challenge.generator, privateKey),
            isPublicKey(ourPublicKey, below: challenge.prime),
            let sharedSecret = group.power(challenge.publicKey, privateKey)
        else { throw .malformed }

        let login = try field(Data(username.utf8)) + field(password.reveal())
        let key = Array(Insecure.MD5.hash(data: sharedSecret))
        return try encrypt(login, key: key, algorithm: kCCAlgorithmAES) + ourPublicKey
    }

    /// Rejects 0, 1 and prime - 1, which would make the shared secret predictable.
    private static func isPublicKey(_ key: [UInt8], below prime: [UInt8]) -> Bool {
        guard key.count == prime.count, let lastOfPrime = prime.last, let lastOfKey = key.last else {
            return false
        }
        let highest = prime.dropLast() + [lastOfPrime - 1]
        let isAboveOne = lastOfKey > 1 || key.dropLast().contains { $0 != 0 }
        return isAboveOne && key.lexicographicallyPrecedes(highest)
    }

    /// A text that ends in a zero byte, padded with random bytes to 64.
    private static func field(_ text: Data) throws(RFBError) -> [UInt8] {
        guard text.count < 64, !text.contains(0) else { throw .loginRejected }
        return text + [0] + randomBytes(63 - text.count)
    }

    private static func randomBytes(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in .random(in: .min ... .max, using: &generator) }
    }

    private static func encrypt(
        _ input: [UInt8],
        key: [UInt8],
        algorithm: Int
    ) throws(RFBError) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: input.count)
        var written = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(algorithm),
            CCOptions(kCCOptionECBMode),
            key,
            key.count,
            nil,
            input,
            input.count,
            &output,
            output.count,
            &written
        )
        guard status == kCCSuccess, written == input.count else { throw .malformed }
        return output
    }
}

extension UInt8 {
    fileprivate var bitReversed: UInt8 {
        (0..<8).reduce(0) { $0 << 1 | (self >> $1 & 1) }
    }
}
