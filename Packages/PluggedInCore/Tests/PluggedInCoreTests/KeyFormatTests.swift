import CryptoKit
import Foundation
import Testing

@testable import PluggedInCore

/// The expected values come from `ssh-keygen`.
struct KeyFormatTests {
    @Test func fingerprintMatchesOpenSSH() throws {
        let blob = "AAAAC3NzaC1lZDI1NTE5AAAAIHgtKyexSHvYwsnIOCaFEuxEWQpLZzu+Kzd+waRDg7si"
        let key = HostKey(wireFormat: try #require(Data(base64Encoded: blob)))
        let expected = "SHA256:7a1G6Lj7DlDLG94Xjau2+35xCPHIL9KifMG/dU6UJXY"
        #expect(key.fingerprint.description == expected)
        #expect(HostKeyFingerprint(expected) == key.fingerprint)
    }

    @Test(arguments: ["", "MD5:00:11", "SHA256:", "SHA256:AAAA"])
    func rejectsOtherFingerprints(_ text: String) {
        #expect(HostKeyFingerprint(text) == nil)
    }

    @Test func authorizedKeysLineMatchesOpenSSH() throws {
        let blob =
            "AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBOWVW1DrZpGvKLhdHT2tzhXD1ervT7QCeC4qINQpsN7q+xQRpqwA/gC62Z5fqN18xjGw+C5WafRT8MFWHqVzGqQ="
        let point = try #require(Data(base64Encoded: blob)).suffix(65)
        let key = DevicePublicKey(try P256.Signing.PublicKey(x963Representation: point))
        #expect(key.authorizedKeysLine(label: "iphone") == "ecdsa-sha2-nistp256 \(blob) iphone")
    }

    @Test func labelCannotAddALine() {
        let key = DevicePublicKey(P256.Signing.PrivateKey().publicKey)
        let line = key.authorizedKeysLine(label: "Ana's iPhone\nssh-rsa AAAA")
        #expect(line.hasSuffix(" Ana-s-iPhone-ssh-rsa-AAAA"))
        #expect(!line.contains("\n"))
    }

    @Test func secretsStayOutOfText() {
        let credential = ScreenCredential(username: "ana", password: Secret("hunter2"))
        var dumped = ""
        dump(credential, to: &dumped)
        #expect(!"\(credential) \(String(reflecting: credential)) \(dumped)".contains("hunter2"))
    }
}
