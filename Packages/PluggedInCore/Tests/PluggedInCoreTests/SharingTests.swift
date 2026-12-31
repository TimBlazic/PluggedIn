import CryptoKit
import Foundation
import Testing

@testable import PluggedInCore

struct SharingTests {
    private let code = try! PairingCode(
        scanned:
            "pluggedin://pair?v=1&name=Ana%E2%80%99s%20Mac%20%26%20co&addr=mac.example.ts.net&user=ana&os=macos"
            + "&port=2222&screen=vnc:5900&mac=02:00:5e:10:00:01"
            + "&fp=SHA256%3A47DEQpj8HBSa%2B%2FTImW%2B5JCeuQeRkm5NMpJWZG3hSuFU",
        id: UUID()
    )
    private let key = DevicePublicKey(P256.Signing.PrivateKey().publicKey)

    @Test func aPairingCodeSurvivesBeingWrittenAndRead() throws {
        #expect(try PairingCode(scanned: code.text, id: code.host.id) == code)
    }

    @Test func aComputerSurvivesBeingWrittenAndRead() throws {
        let computer = SharedComputer(
            code: code,
            machine: .macMini,
            answers: [UUID(): .allowed, UUID(): .declined]
        )
        let data = try computer.encoded()
        #expect(SharedComputer(id: computer.id.uuidString, encoded: data) == computer)
        #expect(try computer.encoded() == data)
    }

    @Test func aRequestSurvivesBeingWrittenAndRead() throws {
        let request = PairingRequest(computer: UUID(), deviceName: "iPhone", key: key)
        let data = try request.encoded()
        #expect(PairingRequest(fingerprint: key.fingerprint, encoded: data) == request)
    }

    @Test func refusesARequestUnderAnotherKeysName() throws {
        let other = DevicePublicKey(P256.Signing.PrivateKey().publicKey)
        let data = try PairingRequest(computer: UUID(), deviceName: "iPhone", key: key).encoded()
        #expect(PairingRequest(fingerprint: other.fingerprint, encoded: data) == nil)
    }

    @Test func leavesOutEntriesItCannotRead() throws {
        let id = UUID().uuidString
        #expect(SharedComputer(id: id, encoded: Data("{}".utf8)) == nil)
        #expect(SharedComputer(id: "mac", encoded: try SharedComputer(code: code).encoded()) == nil)
        let newer = try #require(String(data: SharedComputer(code: code).encoded(), encoding: .utf8))
            .replacing(#""version":1"#, with: #""version":2"#)
        #expect(SharedComputer(id: id, encoded: Data(newer.utf8)) == nil)
    }

    @Test func aDeviceNameCannotAddALine() {
        let request = PairingRequest(computer: UUID(), deviceName: "iPhone\nssh-rsa AAAA evil", key: key)
        #expect(!request.deviceName.contains("\n"))
        #expect(!key.authorizedKeysLine(deviceName: "iPhone\nssh-rsa AAAA evil").contains("\n"))
    }

    @Test func acceptsOnlyValidKeys() {
        #expect(DevicePublicKey(x963Representation: key.x963Representation) == key)
        #expect(DevicePublicKey(x963Representation: Data(repeating: 4, count: 65)) == nil)
        #expect(DevicePublicKey(x963Representation: Data()) == nil)
    }

    @Test func theCheckCodeDependsOnlyOnTheKey() {
        #expect(key.checkCode.wholeMatch(of: /[A-HJ-NP-Z2-9]{4} [A-HJ-NP-Z2-9]{4}/) != nil)
        #expect(DevicePublicKey(x963Representation: key.x963Representation)?.checkCode == key.checkCode)
        #expect(DevicePublicKey(P256.Signing.PrivateKey().publicKey).checkCode != key.checkCode)
    }

    @Test func followsWhatChangedOnTheMacAndKeepsWhatTheOwnerEdited() throws {
        var host = SharedComputer(code: code).host
        host.name = "Studio"
        host.screen = nil
        var moved = SharedComputer(code: code)
        moved.code.host.address = try #require(HostAddress("new.example.ts.net"))

        let followed = host.following(moved)

        #expect(followed.address.rawValue == "new.example.ts.net")
        #expect(followed.name == "Studio")
        #expect(followed.screen == nil)
        #expect(followed.following(moved) == followed)
    }

    @Test func wakeHelperSurvivesBatteryPowerAndRelaunch() throws {
        let mains = SharedComputer(code: code)
        let helper = UUID()
        var host = mains.host
        host.wake?.helper = helper
        var battery = mains
        battery.code.host.wake = nil
        host = host.following(battery)
        #expect(host.wake == nil)
        battery.code.host.port = .ssh
        host = host.following(battery)
        let restored = try JSONDecoder().decode(Host.self, from: JSONEncoder().encode(host))
        #expect(restored.following(mains).wake?.helper == helper)
    }

    @Test func wakeWithoutAHelperStaysThatWayAfterBatteryPower() throws {
        let mains = SharedComputer(code: code)
        var host = mains.host
        host.wake?.helper = UUID()
        var battery = mains
        battery.code.host.wake = nil
        host = host.following(battery)
        // The owner sets wake up again meanwhile, and chooses no helper.
        host.wake = mains.host.wake
        #expect(host.following(mains).wake == mains.host.wake)
    }

    @Test func anOlderICloudPairingStillFollowsTheMac() throws {
        var mac = SharedComputer(code: code)
        var host = mac.host
        host.shared?.computerID = nil
        let saved = try JSONEncoder().encode(host)
        let restored = try JSONDecoder().decode(Host.self, from: saved)
        mac.code.host.address = try #require(HostAddress("new.example.ts.net"))
        #expect(restored.following(mac).address == mac.host.address)
    }

    @Test func aComputerFromAQRCodeDoesNotFollowICloud() throws {
        var moved = SharedComputer(code: code)
        moved.code.host.address = try #require(HostAddress("new.example.ts.net"))
        #expect(code.host.following(moved) == code.host)
    }

    @Test func readsComputersSavedBeforeTheyCouldBeShared() throws {
        let data = try JSONEncoder().encode(code.host)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("shared"))
        #expect(try JSONDecoder().decode(Host.self, from: data) == code.host)
    }
}
