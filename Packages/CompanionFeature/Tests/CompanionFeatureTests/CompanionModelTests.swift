import CryptoKit
import Foundation
import PluggedInCore
import Testing

@testable import CompanionFeature

@MainActor
struct CompanionModelTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let exchange = InMemoryPairingExchange()
    private let key = DevicePublicKey(P256.Signing.PrivateKey().publicKey)
    private var keys: AuthorizedKeys { AuthorizedKeys(folder: folder.appending(path: ".ssh")) }
    private var file: CompanionStateFile {
        CompanionStateFile(url: folder.appending(path: "companion.json"))
    }

    private func makeModel(owner: any OwnerAuthenticating = FakeOwnerAuthenticator()) -> CompanionModel {
        CompanionModel(
            inspector: SampleInspector(),
            exchange: exchange,
            owner: owner,
            keys: keys,
            file: file
        )
    }

    private func ask(_ computer: SharedComputer.ID? = nil) async throws -> PairingRequest {
        let request = PairingRequest(
            computer: try computer ?? file.load().computer,
            deviceName: "iPhone",
            key: key
        )
        try await exchange.send(request)
        return request
    }

    private func answer(to request: PairingRequest) async throws -> PairingAnswer? {
        try await exchange.computers().first?.answers[request.id]
    }

    @Test func aRequestChangesNothingUntilTheOwnerAnswers() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        #expect(model.waiting == [request])
        #expect(try !keys.contains(key))
        #expect(try await answer(to: request) == nil)
    }

    @Test func allowingLetsTheIPhoneIn() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        #expect(model.problem == nil)
        #expect(model.waiting.isEmpty)
        #expect(try keys.contains(key))
        #expect(try await answer(to: request) == .allowed)
        #expect(try file.load().phones == model.phones)
    }

    @Test(arguments: [
        (OwnerAuthenticationError.cancelled, nil), (.failed, CompanionModel.Problem.notConfirmed),
        (.unavailable, .noPassword),
    ])
    func withoutAConfirmationNobodyGetsIn(
        error: OwnerAuthenticationError,
        problem: CompanionModel.Problem?
    ) async throws {
        let model = makeModel(owner: FakeOwnerAuthenticator(error: error))
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        #expect(model.problem == problem)
        #expect(model.waiting == [request])
        #expect(model.phones.isEmpty)
        #expect(try !keys.contains(key))
        #expect(try await answer(to: request) == nil)
    }

    @Test func aWithdrawnRequestIsNotAllowed() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        try await exchange.withdrawRequest(of: key)
        await model.allow(request)
        #expect(model.problem == .requestGone)
        #expect(try !keys.contains(key))
    }

    @Test func aDeclinedIPhoneCanAskAgain() async throws {
        let model = makeModel()
        let first = try await ask()
        await model.inspect()
        await model.decline(first)
        #expect(model.waiting.isEmpty)
        #expect(try await answer(to: first) == .declined)
        let second = try await ask()
        await model.inspect()
        #expect(model.waiting == [second])
        #expect(try await answer(to: second) == nil)
    }

    @Test func ignoresRequestsForAnotherMac() async throws {
        let model = makeModel()
        _ = try await ask(UUID())
        await model.inspect()
        #expect(model.waiting.isEmpty)
    }

    @Test func removingAnIPhoneTakesOnlyItsOwnLine() async throws {
        let other = "ecdsa-sha2-nistp256 AAAA pluggedin-iPhone"
        try keys.add(other)
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        try await exchange.withdrawRequest(of: key)
        await model.remove(try #require(model.phones.first))
        #expect(model.phones.isEmpty)
        let file = folder.appending(path: ".ssh/authorized_keys")
        #expect(try String(contentsOf: file, encoding: .utf8) == other + "\n")
    }

    @Test func aKeyFromAQRCodeStaysWhenTheIPhoneIsRemoved() async throws {
        try keys.add(key.authorizedKeysLine(deviceName: "iPhone"))
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        let phone = try #require(model.phones.first)
        #expect(phone.wasPairedBefore)
        await model.remove(phone)
        #expect(try keys.contains(key))
    }

    @Test func allowingAndRemovingAnExistingPhonePreservesItsRestrictions() async throws {
        let line = "from=\"192.0.2.1\",restrict " + key.authorizedKeysLine(deviceName: "iPhone")
        try keys.add(line)
        let url = folder.appending(path: ".ssh/authorized_keys")
        let original = try Data(contentsOf: url)
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        #expect(try await answer(to: request) == .allowed)
        #expect(try Data(contentsOf: url) == original)
        let phone = try #require(model.phones.first)
        #expect(phone.wasPairedBefore)
        await model.remove(phone)
        #expect(try Data(contentsOf: url) == original)
    }

    @Test func removingSaysSoIfTheOwnerRestrictedTheLineSince() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        let url = folder.appending(path: ".ssh/authorized_keys")
        let restricted = Data(("restrict " + key.authorizedKeysLine(deviceName: "iPhone") + "\n").utf8)
        try restricted.write(to: url)
        await model.remove(try #require(model.phones.first))
        #expect(model.problem == .keyStillThere)
        #expect(try Data(contentsOf: url) == restricted)
        let phone = try #require(model.phones.first)
        #expect(phone.wasPairedBefore)
        await model.remove(phone)
        #expect(model.phones.isEmpty)
    }

    /// Earlier versions added a bare copy next to a restricted key.
    @Test func removingTheAddedCopySaysSoIfAnotherLineHasTheKey() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        let restricted = "restrict " + key.authorizedKeysLine(deviceName: "iPhone")
        try keys.add(restricted)
        await model.remove(try #require(model.phones.first))
        #expect(model.problem == .keyStillThere)
        let url = folder.appending(path: ".ssh/authorized_keys")
        #expect(try String(contentsOf: url, encoding: .utf8) == restricted + "\n")
        #expect(model.phones.first?.wasPairedBefore == true)
    }

    @Test func aKeyThatWasUndoneNeedsANewConfirmation() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        try keys.remove(key.authorizedKeysLine(deviceName: "iPhone"))
        await model.inspect()
        #expect(model.phones.isEmpty)
        #expect(model.waiting == [request])
        #expect(try await answer(to: request) == nil)
    }

    @Test func aHiddenMacLeavesICloudAndKeepsItsIPhones() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        await model.setSharing(false)
        await model.inspect()
        #expect(try await exchange.computers().isEmpty)
        #expect(try keys.contains(key))
        await model.setSharing(true)
        #expect(try await exchange.computers().count == 1)
    }

    @Test func aLockedKeychainForgetsNothing() async throws {
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await exchange.fail(with: NotAvailableError())
        await model.inspect()
        #expect(!model.isKeychainAvailable)
        #expect(model.waiting == [request])
        await exchange.fail(with: nil)
        await model.inspect()
        #expect(model.isKeychainAvailable)
    }

    @Test func aMacKeepsItsIdentityAndStopsIfThatIsDamaged() async throws {
        _ = makeModel()
        let computer = try file.load().computer
        await makeModel().inspect()
        #expect(try await exchange.computers().first?.id == computer)

        try Data("?".utf8).write(to: file.url)
        let damaged = makeModel()
        #expect(damaged.problem == .stateUnreadable)
        let request = try await {
            let request = PairingRequest(computer: computer, deviceName: "iPhone", key: key)
            try await exchange.send(request)
            return request
        }()
        await damaged.allow(request)
        #expect(try !keys.contains(key))
        #expect(try Data(contentsOf: file.url) == Data("?".utf8))
    }

    @Test func nothingIsAllowedIfTheKeyCannotBeSaved() async throws {
        let blocked = folder.appending(path: ".ssh/authorized_keys")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let model = makeModel()
        let request = try await ask()
        await model.inspect()
        await model.allow(request)
        #expect(model.problem == .keyNotSaved)
        #expect(model.phones.isEmpty)
        #expect(try await answer(to: request) == nil)
    }
}

private struct SampleInspector: ComputerInspecting {
    func report() async -> ComputerReport { .sample }
}
