import Foundation
import PluggedInCore
import Testing

@testable import CompanionFeature

struct ToolOutputTests {
    private func address(_ json: String) -> String? {
        TailscaleStatus(json: Data(json.utf8))?.address?.rawValue
    }

    @Test func usesTheNameInANetworkWithNames() {
        #expect(
            address(
                #"{"BackendState":"Running","Self":{"DNSName":"mac.example.ts.net.","TailscaleIPs":["100.64.0.7"]},"CurrentTailnet":{"MagicDNSEnabled":true}}"#
            ) == "mac.example.ts.net"
        )
    }

    @Test func usesTheIPv4AddressWithoutNames() {
        #expect(
            address(
                #"{"BackendState":"Running","Self":{"DNSName":"mac.example.ts.net.","TailscaleIPs":["fd7a:115c:a1e0::7","100.64.0.7"]},"CurrentTailnet":{"MagicDNSEnabled":false}}"#
            ) == "100.64.0.7"
        )
    }

    @Test(arguments: [
        #"{"BackendState":"Stopped","Self":{"DNSName":"mac.example.ts.net."}}"#,
        #"{"BackendState":"NeedsLogin"}"#, "", "[]",
    ])
    func hasNoAddressWhileDisconnected(json: String) {
        #expect(address(json) == nil)
    }

    @Test func readsTheNetworkCard() {
        #expect(NetworkWake.isOn(settings: "System-wide power settings:\n womp                 1\n"))
        #expect(!NetworkWake.isOn(settings: " womp                 0\n"))
        #expect(NetworkWake.interface(route: "   gateway: 192.0.2.1\n  interface: en0\n") == "en0")
        #expect(NetworkWake.interface(route: "  interface: utun4\n") == nil)
        #expect(
            NetworkWake.address(interface: "en0: flags=8863\n\tether 02:00:5e:10:00:01\n")
                == MACAddress("02:00:5e:10:00:01")
        )
    }

    @Test func aHostKeyFileHasTheFingerprintOpenSSHPrints() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = folder.appending(path: "key").path
        try run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key)
        let printed = try run("/usr/bin/ssh-keygen", "-lf", key + ".pub")
        let file = try String(contentsOfFile: key + ".pub", encoding: .utf8)
        let fingerprint = try #require(HostKey(publicKeyFile: file)).fingerprint.description
        #expect(printed.contains(" \(fingerprint) "))
        #expect(HostKey(publicKeyFile: "nonsense") == nil)
    }

    @Test func aMacWithoutRemoteLoginHasNoCode() {
        var report = ComputerReport.sample
        #expect(report.code(id: UUID())?.host.screen == .vnc(port: .vnc))
        report.isScreenSharingOn = false
        #expect(report.code(id: UUID())?.host.screen == nil)
        report.isRemoteLoginOn = false
        #expect(report.code(id: UUID()) == nil)
        report = .sample
        report.mayLogIn = false
        #expect(report.code(id: UUID()) == nil)
        report = .sample
        report.fingerprints = []
        #expect(report.code(id: UUID()) == nil)
        report = .sample
        report.tailscale = .disconnected
        #expect(report.code(id: UUID()) == nil)
    }
}

@discardableResult
func run(_ path: String, _ arguments: String...) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return String(decoding: data, as: UTF8.self)
}

extension ComputerReport {
    static let sample = ComputerReport(
        name: "Mac mini",
        username: "ana",
        machine: .macMini,
        tailscale: .connected(HostAddress("mac.example.ts.net")!),
        isRemoteLoginOn: true,
        mayLogIn: true,
        isScreenSharingOn: true,
        isRemoteManagementOn: false,
        fingerprints: [HostKey(wireFormat: Data("key".utf8)).fingerprint],
        wakeAddress: nil
    )
}
