import CryptoKit
import Foundation
import PluggedInCore
import Testing

@testable import CompanionFeature

struct AuthorizedKeysTests {
    private let home = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var folder: URL { home.appending(path: ".ssh") }
    private var file: URL { folder.appending(path: "authorized_keys") }
    private var keys: AuthorizedKeys { AuthorizedKeys(folder: folder) }
    private let key = DevicePublicKey(P256.Signing.PrivateKey().publicKey)
    private var line: String { key.authorizedKeysLine(deviceName: "iPhone") }

    @Test func createsPrivateFilesThatOpenSSHCanRead() throws {
        try keys.add(line)
        #expect(try permissions(folder) == 0o700)
        #expect(try permissions(file) == 0o600)
        #expect(try String(contentsOf: file, encoding: .utf8) == line + "\n")
        #expect(try run("/usr/bin/ssh-keygen", "-lf", file.path).contains(key.fingerprint))
        #expect(try keys.contains(key))
    }

    @Test(arguments: [
        "ssh-ed25519 AAAA old", "ssh-ed25519 AAAA old\n", "# note\n\nssh-rsa BBBB x\n\n", "caf\u{e9}\r\n", "",
    ])
    func addingAndRemovingLeavesTheRestAlone(old: String) throws {
        try write(old)
        try keys.add(line)
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix(old))
        #expect(try keys.contains(key))
        try keys.remove(line)
        let end = old.isEmpty || old.utf8.last == UInt8(ascii: "\n") ? "" : "\n"
        #expect(try String(contentsOf: file, encoding: .utf8) == old + end)
    }

    @Test func recognizesAKeyWithAnotherLabelButNotADisabledOne() throws {
        try write("#\(line)\n")
        #expect(try !keys.contains(key))
        try write(key.authorizedKey + " something else\n")
        #expect(try keys.contains(key))
        try write(key.authorizedKey)
        #expect(try keys.contains(key))
    }

    @Test func recognizesOptionsAndWhitespaceButIgnoresComments() throws {
        let spaced = key.authorizedKey.replacing(" ", with: "\t")
        try write(" \tcommand=\"echo \\\"hello world\\\"\",restrict\t\(spaced)\r\n")
        #expect(try keys.contains(key))
        try write("  # \(line)\nssh-ed25519 AAAA \(line)\n\(key.authorizedKey)extra\n")
        #expect(try !keys.contains(key))
    }

    /// OpenSSH only escapes a quote. A backslash before another backslash is an ordinary character.
    @Test func readsBackslashesInOptionsLikeOpenSSH() throws {
        try write(#"command="a\\" b" "# + line + "\n")
        #expect(try keys.contains(key))
        try write(#"command="C:\\folder\\" "# + line + "\n")
        #expect(try !keys.contains(key))
    }

    @Test func removesOnlyTheSameLine() throws {
        let other = key.authorizedKey + " pluggedin-other\n"
        try write(other)
        try keys.remove(line)
        #expect(try String(contentsOf: file, encoding: .utf8) == other)
    }

    @Test func keepsALinkAndItsPermissions() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = home.appending(path: "dotfiles-keys")
        try Data("ssh-rsa AAAA x\n".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)

        try keys.add(line)
        #expect(try permissions(target) == 0o644)
        try keys.remove(line)

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == target.path)
        #expect(try String(contentsOf: target, encoding: .utf8) == "ssh-rsa AAAA x\n")
        #expect(try permissions(target) == 0o644)
    }

    @Test func aFileThatCannotBeReadIsNotEmpty() throws {
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try keys.contains(key) }
        #expect(throws: (any Error).self) { try keys.add(line) }
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func permissions(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
}
