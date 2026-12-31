import CryptoKit
import Foundation
import NIOSSH
import PluggedInCore
import Synchronization
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct PairingTests {
    private let credentials = InMemoryCredentialStore()

    @Test func installsTheKeyAndPinsTheComputer() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        server.update { behavior in
            behavior.exec = { [weak server] command, _ in
                // Stands in for the script: the server accepts the key once it has run.
                server?.update {
                    $0.authorizedKeys = Set(
                        command.matches(of: /'(ecdsa-sha2-nistp256 [^ ']+)/).map { String($0.1) }
                    )
                }
                return ExecReply()
            }
        }
        let host = try server.host()
        try await connector.pair(host, expecting: [server.fingerprint], password: Secret("right"))
        #expect(server.logins.map { $0.split(separator: " ")[1] } == ["password", "key"])
        #expect(await trust.isPaired(host.id))
        await #expect(throws: Never.self) { try await connector.connect(to: host).close() }
    }

    @Test func neverSendsThePasswordToAnotherComputer() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        let other = try hostKeyFingerprint(of: NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey()))
        let host = try server.host()
        let presented = try server.fingerprint
        await #expect(throws: HostTrustError.unknownHost(presented: presented)) {
            try await connector.pair(host, expecting: [other], password: Secret("right"))
        }
        await #expect(throws: HostTrustError.unknownHost(presented: presented)) {
            try await connector.pair(host, expecting: [], password: Secret("right"))
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.logins.isEmpty)
        #expect(await !trust.isPaired(host.id))
    }

    @Test func triesAWrongPasswordOnce() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        let host = try server.host()
        await #expect(throws: HostConnectionError.authenticationFailed) {
            try await connector.pair(host, expecting: [server.fingerprint], password: Secret("wrong"))
        }
        #expect(server.logins == ["ana password wrong"])
        #expect(await !trust.isPaired(host.id))
    }

    @Test func pinsNothingIfTheScriptFails() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        server.update { $0.exec = { _, _ in ExecReply(status: 1) } }
        let host = try server.host()
        await #expect(throws: RemoteFileError.self) {
            try await connector.pair(host, expecting: [server.fingerprint], password: Secret("right"))
        }
        #expect(await !trust.isPaired(host.id))
    }

    @Test func pinsNothingIfTheNewKeyDoesNotWork() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        let host = try server.host()
        await #expect(throws: HostConnectionError.authenticationFailed) {
            try await connector.pair(host, expecting: [server.fingerprint], password: Secret("right"))
        }
        #expect(await !trust.isPaired(host.id))
    }

    @Test func pinsAComputerThatAlreadyAcceptsTheKey() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        let host = try server.host()
        await #expect(throws: HostConnectionError.authenticationFailed) {
            try await connector.pair(host, expecting: [server.fingerprint])
        }
        #expect(await !trust.isPaired(host.id))

        let line = await credentials.signingKey().publicKey.authorizedKey
        server.update { $0.authorizedKeys = [line] }
        try await connector.pair(host, expecting: [server.fingerprint])
        #expect(await trust.isPaired(host.id))
    }

    @Test func neverOffersTheKeyToAnotherComputer() async throws {
        let (server, trust, connector) = try await unpaired()
        defer { server.stop() }
        let host = try server.host()
        await #expect(throws: HostTrustError.unknownHost(presented: try server.fingerprint)) {
            try await connector.pair(host, expecting: [])
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.logins.isEmpty)
        #expect(await !trust.isPaired(host.id))
    }

    private func unpaired() async throws -> (TestSSHServer, InMemoryTrustStore, SSHConnector) {
        let server = try await TestSSHServer(.init(password: "right"))
        let trust = InMemoryTrustStore()
        return (server, trust, SSHConnector(trust: trust, credentials: credentials))
    }
}

struct KeyInstallerTests {
    private let publicKey = DeviceSigningKey.software(P256.Signing.PrivateKey()).publicKey

    /// The setup scripts' undo finds the lines by this prefix.
    @Test(arguments: [HostPlatform.macOS, .linux, .windows])
    func labelsTheKeySoThatUndoFindsIt(platform: HostPlatform) throws {
        let line = publicKey.authorizedKeysLine(label: "pluggedin-Ana-s-iPhone")
        let command = KeyInstaller(publicKey: publicKey, deviceName: "Ana's iPhone").command(for: platform)
        guard case .script(let script) = command.body else { return #expect(Bool(false)) }
        #expect(line.hasPrefix("ecdsa-sha2-nistp256 "))
        #expect(script.contains("line='\(line)'\n"))
    }

    @Test func theWindowsScriptFitsOnACommandLine() throws {
        let name = String(repeating: "x", count: 500)
        let command = KeyInstaller(publicKey: publicKey, deviceName: name).command(for: .windows)
        #expect(throws: Never.self) { try CommandLineEncoder(platform: .windows).commandLine(for: command) }
    }

    #if os(macOS)
        @Test func createsPrivateFiles() throws {
            let home = try TemporaryFolder()
            try install(in: home.url)
            #expect(try contents(home.url) == line)
            #expect(try permissions(home.url.appending(path: ".ssh")) == 0o700)
            #expect(try permissions(home.url.appending(path: ".ssh/authorized_keys")) == 0o600)
        }

        @Test(arguments: [
            "ssh-ed25519 AAAA old", "ssh-ed25519 AAAA old\n", "# note\n\nssh-rsa BBBB x\n\n", "",
        ])
        func keepsExistingLinesAndRunsTwice(old: String) throws {
            let home = try TemporaryFolder()
            let folder = home.url.appending(path: ".ssh")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(old.utf8).write(to: folder.appending(path: "authorized_keys"))
            try install(in: home.url)
            let expected = old.isEmpty || old.hasSuffix("\n") ? old + line : old + "\n" + line
            #expect(try contents(home.url) == expected)
            try install(in: home.url, deviceName: "Renamed")
            #expect(try contents(home.url) == expected)
        }

        @Test func aDisabledCopyOfTheKeyDoesNotCount() throws {
            let home = try TemporaryFolder()
            let folder = home.url.appending(path: ".ssh")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(("#" + line).utf8).write(to: folder.appending(path: "authorized_keys"))
            try install(in: home.url)
            #expect(try contents(home.url) == "#" + line + line)
        }

        @Test(arguments: [#"command="echo hello world",restrict"#, #"command="a\\" b""#])
        func keepsOptionsOnAnExistingKey(options: String) throws {
            let home = try TemporaryFolder()
            let folder = home.url.appending(path: ".ssh")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let restricted = options + "\t" + line
            try Data(restricted.utf8).write(to: folder.appending(path: "authorized_keys"))
            try install(in: home.url)
            #expect(try contents(home.url) == restricted)
        }

        @Test func removesWriteAccessOfOthersOnly() throws {
            let home = try TemporaryFolder()
            let folder = home.url.appending(path: ".ssh")
            let file = folder.appending(path: "authorized_keys")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: file)
            #expect(chmod(folder.path, 0o775) == 0)
            #expect(chmod(file.path, 0o664) == 0)
            try install(in: home.url)
            #expect(try permissions(folder) == 0o755)
            #expect(try permissions(file) == 0o644)
        }

        private var line: String { publicKey.authorizedKeysLine(label: "pluggedin-iPhone") + "\n" }

        /// Runs the real command with a temporary home folder.
        private func install(in home: URL, deviceName: String = "iPhone") throws {
            let command = KeyInstaller(publicKey: publicKey, deviceName: deviceName).command(for: .macOS)
            let process = Process()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", try CommandLineEncoder(platform: .macOS).commandLine(for: command)]
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }

        private func contents(_ home: URL) throws -> String {
            try String(contentsOf: home.appending(path: ".ssh/authorized_keys"), encoding: .utf8)
        }

        private func permissions(_ url: URL) throws -> Int {
            var info = stat()
            try #require(stat(url.path, &info) == 0)
            return Int(info.st_mode) & 0o777
        }
    #endif
}
