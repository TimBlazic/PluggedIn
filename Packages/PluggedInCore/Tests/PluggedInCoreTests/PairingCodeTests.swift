import Foundation
import Testing

@testable import PluggedInCore

struct PairingCodeTests {
    private static let fingerprint = "SHA256:47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU"
    private static let encoded = "SHA256%3A47DEQpj8HBSa%2B%2FTImW%2B5JCeuQeRkm5NMpJWZG3hSuFU"
    private static let minimal = "pluggedin://pair?v=1&name=Mac&addr=mac&user=ana&os=macos&fp=\(encoded)"

    @Test func readsEveryField() throws {
        let code = try PairingCode(
            scanned: "pluggedin://pair?v=1&name=Office%20PC&addr=100.64.0.7&port=2222&user=CORP%5Cana"
                + "&os=windows&screen=rdp:3389&mac=aa:bb:cc:00:11:22&fp=\(Self.encoded)"
        )
        #expect(code.host.name == "Office PC")
        #expect(code.host.address.rawValue == "100.64.0.7")
        #expect(code.host.port.rawValue == 2222)
        #expect(code.host.username == #"CORP\ana"#)
        #expect(code.host.platform == .windows)
        #expect(code.host.screen == .rdp(port: .rdp))
        #expect(code.host.wake?.macAddress == MACAddress("aa:bb:cc:00:11:22"))
        #expect(code.fingerprints.map(\.description) == [Self.fingerprint])
    }

    @Test func fillsInDefaults() throws {
        let host = try PairingCode(scanned: Self.minimal).host
        #expect(host.port == .ssh)
        #expect(host.screen == nil)
        #expect(host.wake == nil)
    }

    @Test(arguments: [
        ("https://example.com", PairingCodeError.notAPairingCode),
        ("pluggedin://other?v=1", .notAPairingCode),
        (minimal.replacing("v=1", with: "v=2"), .unsupportedVersion),
        (minimal.replacing("&fp=\(encoded)", with: ""), .missing("fp")),
        (minimal.replacing("user=ana", with: "user="), .missing("user")),
        (minimal.replacing("user=ana", with: "user=a%0Ab"), .invalid("user")),
        (minimal.replacing("os=macos", with: "os=beos"), .invalid("os")),
        (minimal + "&addr=evil", .invalid("addr")),
        (minimal + "&port=0", .invalid("port")),
        (minimal + "&screen=ftp:21", .invalid("screen")),
        (minimal + "&fp=SHA256%3Ashort", .invalid("fp")),
    ])
    func rejects(_ text: String, _ error: PairingCodeError) {
        #expect(throws: error) { try PairingCode(scanned: text) }
    }
}
