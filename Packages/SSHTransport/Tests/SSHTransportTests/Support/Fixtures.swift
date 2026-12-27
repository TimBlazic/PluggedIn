import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import PluggedInCore

@testable import SSHTransport

/// Foundation has a type with the same name on the Mac.
typealias Host = PluggedInCore.Host

/// A phone that is paired with a test server.
struct PairedPhone {
    let server: TestSSHServer
    let trust = InMemoryTrustStore()
    let credentials = InMemoryCredentialStore()
    let host: Host
    let connector: SSHConnector

    init(
        _ behavior: TestSSHServer.Behavior = .init(),
        platform: HostPlatform = .linux,
        timing: SSHConnection.Timing = .init()
    ) async throws {
        server = try await TestSSHServer(behavior)
        host = try server.host(platform: platform)
        connector = SSHConnector(trust: trust, credentials: credentials, timing: timing)
        let key = await String(openSSHPublicKey: NIOSSHPrivateKey(credentials.signingKey()).publicKey)
        server.update { $0.authorizedKeys.insert(key) }
        await trust.pin([try server.fingerprint], for: host.id)
    }

    func connect() async throws -> any HostSession { try await connector.connect(to: host) }
}

/// Deletes itself when the test ends.
final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "ssh-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
    for _ in 0..<500 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

func randomData(_ count: Int) -> Data {
    var generator = SystemRandomNumberGenerator()
    var data = Data(capacity: count + 8)
    while data.count < count { withUnsafeBytes(of: generator.next()) { data.append(contentsOf: $0) } }
    return data.prefix(count)
}
