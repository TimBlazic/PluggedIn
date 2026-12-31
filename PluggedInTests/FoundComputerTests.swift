import Foundation
import PluggedInCore
import Testing

@testable import PluggedIn

/// Macs that arrive through iCloud Keychain. The test plays the Mac's part.
struct FoundComputerTests {
    private let exchange = InMemoryPairingExchange([.sample])
    private let defaults: UserDefaults
    private let app: AppModel

    init() throws {
        defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        app = Self.app(hosts: [], exchange: exchange, defaults: defaults)
    }

    private static func app(
        hosts: [Host],
        exchange: InMemoryPairingExchange,
        defaults: UserDefaults
    ) -> AppModel {
        var dependencies = AppDependencies.demo(hosts: hosts)
        dependencies.exchange = exchange
        return AppModel(dependencies: dependencies, defaults: defaults)
    }

    private func answer(_ answer: PairingAnswer) async throws {
        var computer = SharedComputer.sample
        let request = try #require(try await exchange.requests().first)
        computer.answers[request.id] = answer
        try await exchange.share(computer)
    }

    @Test func aMacIsAddedAfterItAllowsThisIPhone() async throws {
        await app.readSharedComputers()
        #expect(app.foundComputers == [.sample])
        let model = PairingModel(app: app)

        model.add(.sample)
        try await wait { !model.path.isEmpty }

        let request = try #require(try await exchange.requests().first)
        #expect(request.computer == SharedComputer.sample.id)
        #expect(model.path == [.approve(SharedComputer.sample.host, checkCode: request.key.checkCode)])
        #expect(app.hosts.isEmpty)

        try await answer(.allowed)
        try await wait { !model.isWorking }

        #expect(model.path == [.done(SharedComputer.sample.host)])
        #expect(app.hosts.map(\.id) == [SharedComputer.sample.id])
        #expect(app.foundComputers.isEmpty)
        #expect(await app.isPaired(SharedComputer.sample.host))
        #expect(try await exchange.requests().isEmpty)
    }

    @Test func aDeclinedIPhoneAddsNothing() async throws {
        let model = PairingModel(app: app)
        model.add(.sample)
        try await wait { !model.path.isEmpty }

        try await answer(.declined)
        try await wait { !model.isWorking }

        #expect(model.problem == .declined)
        #expect(model.path.isEmpty)
        #expect(app.hosts.isEmpty)
        #expect(await !app.isPaired(SharedComputer.sample.host))
        #expect(try await exchange.requests().isEmpty)
    }

    @Test func cancellingWithdrawsTheRequest() async throws {
        let model = PairingModel(app: app)
        model.add(.sample)
        try await wait { !model.path.isEmpty }

        model.cancel()
        try await wait { !model.isWorking }

        #expect(model.problem == nil)
        #expect(try await exchange.requests().isEmpty)
    }

    @Test func aMacWithAnotherIdentityIsNotAdded() async throws {
        var impostor = SharedComputer.sample
        impostor.code.fingerprints = [HostKey(wireFormat: Data("other".utf8)).fingerprint]
        let model = PairingModel(app: app)
        model.add(impostor)
        try await wait { !model.path.isEmpty }
        let request = try #require(try await exchange.requests().first)
        impostor.answers[request.id] = .allowed
        try await exchange.share(impostor)
        try await wait { !model.isWorking }

        #expect(model.problem == .differentIdentity)
        #expect(app.hosts.isEmpty)
    }

    @Test func waitingSurvivesALockedKeychain() async throws {
        let model = PairingModel(app: app)
        model.add(.sample)
        try await wait { !model.path.isEmpty }
        await exchange.fail(with: NotAvailableError())
        try await Task.sleep(for: .seconds(2.5))
        #expect(model.isWorking)
        await exchange.fail(with: nil)
        try await answer(.allowed)
        try await wait { !model.isWorking }
        #expect(app.hosts.count == 1)
    }

    @Test func aMacAddedWithACodeIsNotOfferedAgain() async throws {
        let code = SharedComputer.sample.code.host
        let host = Host(
            name: "Mine",
            address: code.address,
            username: code.username,
            platform: .macOS
        )
        let app = Self.app(hosts: [host], exchange: exchange, defaults: defaults)
        try await app.load()
        await app.readSharedComputers()
        #expect(app.sharedComputers.count == 1)
        #expect(app.foundComputers.isEmpty)
    }

    @Test func pairingAnExistingComputerThroughICloudKeepsItsLocalIDAndFollowsMoves() async throws {
        var mac = SharedComputer.sample
        let host = Host(
            name: "Mine",
            address: mac.host.address,
            username: mac.host.username,
            platform: .macOS
        )
        let app = Self.app(hosts: [host], exchange: exchange, defaults: defaults)
        try await app.load()
        // The fake SSH server derives its key from the local host ID.
        mac.code.fingerprints = [FakeHostConnector.key(of: host).fingerprint]
        try await exchange.share(mac)
        let model = PairingModel(app: app)
        model.add(mac)
        try await wait { !model.path.isEmpty }

        let request = try #require(try await exchange.requests().first)
        mac.answers[request.id] = .allowed
        try await exchange.share(mac)
        try await wait { !model.isWorking }
        try #require(model.problem == nil)
        mac.code.host.address = try #require(HostAddress("moved.example.ts.net"))
        try await exchange.share(mac)
        await app.readSharedComputers()
        #expect(app.hosts.map(\.id) == [host.id])
        #expect(app.hosts.first?.name == "Mine")
        #expect(app.hosts.first?.address == mac.host.address)
        #expect(app.foundComputers.isEmpty)
        #expect(await app.isPaired(host))
    }

    @Test func pairingAgainOnBatteryPowerKeepsTheWakeHelper() async throws {
        let mains = SharedComputer.sample
        let helper = UUID()
        var host = mains.host
        host.wake = WakeSettings(macAddress: try #require(MACAddress("a4:83:e7:12:9b:01")), helper: helper)
        var plugged = mains
        plugged.code.host.wake = host.wake.map { WakeSettings(macAddress: $0.macAddress) }
        host.shared = plugged.host.shared
        var battery = mains
        battery.code.host.wake = nil
        battery.code.fingerprints = [FakeHostConnector.key(of: host).fingerprint]
        let app = Self.app(hosts: [host], exchange: exchange, defaults: defaults)
        try await app.load()
        try await exchange.share(battery)
        await app.readSharedComputers()
        #expect(app.hosts.first?.wake == nil)

        let model = PairingModel(app: app)
        model.add(battery)
        try await wait { !model.path.isEmpty }
        let request = try #require(try await exchange.requests().first)
        battery.answers[request.id] = .allowed
        try await exchange.share(battery)
        try await wait { !model.isWorking }
        try #require(model.problem == nil)

        try await exchange.share(plugged)
        await app.readSharedComputers()
        #expect(app.hosts.first?.wake?.helper == helper)
    }

    @Test func aNewAddressIsFollowedButANewIdentityIsNot() async throws {
        let host = SharedComputer.sample.host
        let app = Self.app(hosts: [host], exchange: exchange, defaults: defaults)
        try await app.load()
        var moved = SharedComputer.sample
        moved.code.host.address = try #require(HostAddress("moved.example.ts.net"))
        let newKey = HostKey(wireFormat: Data("other".utf8))
        moved.code.fingerprints = [newKey.fingerprint]
        try await exchange.share(moved)

        await app.readSharedComputers()

        #expect(app.hosts.first?.address == moved.code.host.address)
        await #expect(throws: HostTrustError.self) {
            try await app.dependencies.trust.verify(newKey, for: host.id)
        }
    }

    @Test func aRequestLeftBehindIsWithdrawnButNotAnotherIPhones() async throws {
        let key = try await app.dependencies.credentials.signingKey().publicKey
        let other = await InMemoryCredentialStore().signingKey().publicKey
        for key in [key, other] {
            try await exchange.send(
                PairingRequest(computer: SharedComputer.sample.id, deviceName: "iPhone", key: key)
            )
        }
        await app.readSharedComputers()
        #expect(try await exchange.requests().map(\.key) == [other])
    }

    @Test func aRequestThatIsWaitingIsNotWithdrawn() async throws {
        let model = PairingModel(app: app)
        model.add(.sample)
        try await wait { !model.path.isEmpty }
        await app.readSharedComputers()
        #expect(try await exchange.requests().count == 1)
        model.cancel()
        try await wait { !model.isWorking }
    }

    @Test func aDeletedMacStaysHiddenOnTheHomePage() async throws {
        let app = Self.app(hosts: [SharedComputer.sample.host], exchange: exchange, defaults: defaults)
        try await app.load()
        await app.readSharedComputers()
        try await app.delete(SharedComputer.sample.host)

        #expect(app.foundComputers.count == 1)
        #expect(app.hiddenComputers == [SharedComputer.sample.id])
        let next = Self.app(hosts: [], exchange: exchange, defaults: defaults)
        #expect(next.hiddenComputers == [SharedComputer.sample.id])
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<600 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }
}
