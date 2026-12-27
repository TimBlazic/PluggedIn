import CryptoKit
import NIOSSH
import PluggedInCore
import Testing

@testable import SSHTransport

struct KeyConversionTests {
    /// The expected fingerprint comes from `ssh-keygen`.
    @Test func hostKeyKeepsItsFingerprint() throws {
        let key = try NIOSSHPublicKey(
            openSSHPublicKey:
                "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHgtKyexSHvYwsnIOCaFEuxEWQpLZzu+Kzd+waRDg7si"
        )
        #expect(HostKey(key)?.fingerprint.description == "SHA256:7a1G6Lj7DlDLG94Xjau2+35xCPHIL9KifMG/dU6UJXY")
    }

    @Test func deviceKeyKeepsItsPublicKey() throws {
        let key = DeviceSigningKey.software(P256.Signing.PrivateKey())
        let line = key.publicKey.authorizedKeysLine(label: "phone")
        #expect(line == String(openSSHPublicKey: NIOSSHPrivateKey(key).publicKey) + " phone")
    }
}
