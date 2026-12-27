import CommonCrypto
import CryptoKit
import Foundation
import PluggedInCore
import Testing

@testable import ScreenFeature

struct VNCLoginTests {
    /// The 1024-bit prime of RFC 2409, section 6.2.
    private let prime = bytes(
        """
        FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
        EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
        EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF
        """
    )

    /// The 4096-bit prime of RFC 5054, which macOS 27 sends with generator 5.
    private let longPrime = bytes(
        """
        FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
        EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
        EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F\
        83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B\
        E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA0510\
        15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7\
        ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C\
        BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A92108011A723C12A787E6D7\
        88719A10BDBA5B2699C327186AF4E23C1A946834B6150BDA2583E9CA2AD44CE8DBBBC2DB04DE8EF92E8EFC141FBECAA6\
        287C59474E6BC05D99B2964FA090C3A2233BA186515BE7ED1F612970CEE2D7AFB81BDD762170481CD0069127D5B05AA9\
        93B4EA988D8FDDC186FFB7DC90A6C08F4DF435C934063199FFFFFFFFFFFFFFFF
        """
    )

    /// The expected value comes from Python's `pow`.
    @Test func raisesToAPowerLikeAnIndependentImplementation() throws {
        let base = bytes(
            """
            2adf561d802a759159fb7ff337f5cae3bf3729c619c60a3cab359eeefb015c33b2df1461aaf8eb18b90074513021da89\
            78206f5c6671e0c07e9e115e4b9e30691c238642ea126a1e48cc11d357c30d8b7628dbd25e63b229f1c4069545de11cc\
            9dea959c212e9c82b1478c281d687c966c377b9aa2bb2edb20035b7399
            """
        )
        let exponent = bytes(
            """
            3fd4235992edcf451a1afe878b33e968617959ce3f1f65a8de5271007814e8a25f2dd97f1cfb10f62827688de6a16a3b\
            0d464138a62332553fc1ea36f17fd374c6a5387777330bdbd7210dff076ce2ef87b0b125ec1d7da0a6eb8c9ebd69fe29\
            d76d4330f1446beab0c11fdecb91ce375bc8fbbcbde5c0994164d8399f767c45
            """
        )
        let expected = bytes(
            """
            72b0f09c98017e7f1109a41426bf63ae02747af0d0e761fd357d0e09887f6e7604c94bde0768880cb21969826426cb31\
            51fe29aac96a278dbd7314af7249928739c18976b40d5832e7ab0feb61a9b275495368b58c1d33399494c498ca6be1f4\
            dd98ff2af282db7f6e5cddd056b318c02f50f3362485ee70d6719864ee406856
            """
        )
        #expect(try #require(ModularExponentiation(modulus: prime)).power(base, exponent) == expected)
    }

    @Test func matchesPlainArithmeticForSmallNumbers() throws {
        let modulus: UInt64 = 0xE5D1
        let group = try #require(ModularExponentiation(modulus: [0xE5, 0xD1]))
        for base in stride(from: UInt64(0), to: modulus, by: 977) {
            for exponent in [UInt64(0), 1, 2, 255, 256, 40_000] {
                let expected = (0..<exponent).reduce(1) { value, _ in value * base % modulus }
                let result = group.power(
                    [UInt8(base >> 8), UInt8(base & 0xFF)],
                    [UInt8(exponent >> 8), UInt8(exponent & 0xFF)]
                )
                #expect(result == [UInt8(expected >> 8), UInt8(expected & 0xFF)])
            }
        }
    }

    @Test func refusesModuliItCannotUse() {
        #expect(ModularExponentiation(modulus: []) == nil)
        #expect(ModularExponentiation(modulus: [0xFE]) == nil)
        #expect(ModularExponentiation(modulus: [0x00, 0xFF]) == nil)
    }

    /// Plays the Mac's part of the login and reads the credentials back.
    @Test(arguments: [false, true])
    func macCanReadTheLogin(isLong: Bool) throws {
        let prime = isLong ? longPrime : prime
        let generator: [UInt8] = isLong ? [0, 5] : [0, 2]
        let group = try #require(ModularExponentiation(modulus: prime))
        let macKey = [UInt8](repeating: 0x5A, count: 64)
        let macPublicKey = try #require(group.power(generator, macKey))
        let response = try VNCLogin.macResponse(
            to: VNCLogin.MacChallenge(generator: generator, prime: prime, publicKey: macPublicKey),
            username: "ana",
            password: Secret("pässword")
        )

        #expect(response.count == 128 + prime.count)
        let shared = try #require(group.power(Array(response.suffix(prime.count)), macKey))
        let login = try decryptAES(Array(response.prefix(128)), key: Array(Insecure.MD5.hash(data: shared)))
        #expect(Array(login.prefix(4)) == Array("ana".utf8) + [0])
        #expect(Array(login[64..<74]) == Array("pässword".utf8) + [0])
    }

    @Test func refusesHostileMacChallenges() throws {
        var highest = prime
        highest[127] -= 1
        let one = [UInt8](repeating: 0, count: 127) + [1]
        let zero = [UInt8](repeating: 0, count: 128)
        for publicKey in [zero, one, highest, prime, []] {
            #expect(throws: RFBError.malformed) { try respond(prime: prime, publicKey: publicKey) }
        }
        let valid = Array(one.dropLast()) + [7]
        #expect(throws: RFBError.malformed) { try respond(prime: zero, publicKey: valid) }
        #expect(throws: RFBError.malformed) { try respond(prime: Array(prime.prefix(64)), publicKey: valid) }
    }

    @Test func refusesLoginsThatDoNotFit() {
        let publicKey = [UInt8](repeating: 0, count: 127) + [7]
        let challenge = VNCLogin.MacChallenge(generator: [0, 2], prime: prime, publicKey: publicKey)
        for username in [String(repeating: "a", count: 64), "ana\0root"] {
            #expect(throws: RFBError.loginRejected) {
                try VNCLogin.macResponse(to: challenge, username: username, password: Secret("x"))
            }
        }
    }

    /// The expected value comes from OpenSSL, with the key bits reversed by hand.
    @Test func answersAClassicChallenge() throws {
        let response = try VNCLogin.passwordResponse(
            challenge: Array(0..<16),
            password: Secret("password, but longer")
        )
        #expect(response == bytes(classicResponse))
        #expect(
            try VNCLogin.passwordResponse(challenge: Array(0..<16), password: Secret("password")) == response
        )
    }

    private func respond(prime: [UInt8], publicKey: [UInt8]) throws -> [UInt8] {
        try VNCLogin.macResponse(
            to: VNCLogin.MacChallenge(generator: [0, 2], prime: prime, publicKey: publicKey),
            username: "ana",
            password: Secret("x")
        )
    }

    private func decryptAES(_ input: [UInt8], key: [UInt8]) throws -> [UInt8] {
        var output = [UInt8](repeating: 0, count: input.count)
        let status = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionECBMode),
            key,
            key.count,
            nil,
            input,
            input.count,
            &output,
            output.count,
            nil
        )
        #expect(status == kCCSuccess)
        return output
    }
}

private let classicResponse = "b866924125c8eebb9debc1db61c538e2"

private func bytes(_ hex: String) -> [UInt8] {
    let digits = Array(hex)
    return stride(from: 0, to: digits.count, by: 2).compactMap {
        UInt8(String(digits[$0..<min($0 + 2, digits.count)]), radix: 16)
    }
}
