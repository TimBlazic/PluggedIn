import Foundation
import Testing

@testable import PluggedInCore

struct NetworkTypesTests {
    @Test(arguments: ["mac-mini", "mac-mini.tail1234.ts.net", "100.64.0.1", "fd7a:115c:a1e0::1", " spaced "])
    func acceptsAddresses(_ text: String) {
        #expect(HostAddress(text) != nil)
    }

    @Test(arguments: ["", "-oProxyCommand=x", ".local", "a b", "a/b", "user@mac", "host:22x", "mač"])
    func rejectsAddresses(_ text: String) {
        #expect(HostAddress(text) == nil)
    }

    @Test func portsStayInRange() {
        #expect(NetworkPort(0) == nil)
        #expect(NetworkPort(65536) == nil)
        #expect(NetworkPort(65535)?.rawValue == 65535)
    }

    @Test func macAddressesAreNormalized() {
        #expect(MACAddress("AA-BB-CC-00-11-22")?.description == "aa:bb:cc:00:11:22")
        #expect(MACAddress("aa:bb:cc:00:11") == nil)
        #expect(MACAddress("aa:bb:cc:00:11:+2") == nil)
    }

    @Test func decodingValidates() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(HostAddress.self, from: Data(#""a b""#.utf8))
        }
    }
}
