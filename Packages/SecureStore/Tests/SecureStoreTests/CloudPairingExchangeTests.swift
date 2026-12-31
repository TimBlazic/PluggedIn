import CryptoKit
import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import SecureStore

struct CloudPairingExchangeTests {
    private let computers = FakeSharedKeychain()
    private let requests = FakeSharedKeychain()
    private var exchange: CloudPairingExchange {
        CloudPairingExchange(computers: computers, requests: requests)
    }

    private func computer() throws -> SharedComputer {
        SharedComputer(
            code: try PairingCode(
                scanned: "pluggedin://pair?v=1&name=Mac&addr=mac&user=ana&os=macos"
                    + "&fp=SHA256%3A47DEQpj8HBSa%2B%2FTImW%2B5JCeuQeRkm5NMpJWZG3hSuFU"
            )
        )
    }

    @Test func writesAnUnchangedComputerOnce() throws {
        var computer = try computer()
        try exchange.share(computer)
        try exchange.share(computer)
        #expect(computers.writes == 1)
        computer.answers[UUID()] = .allowed
        try exchange.share(computer)
        #expect(computers.writes == 2)
        #expect(try exchange.computers() == [computer])
        try exchange.stopSharing(computer.id)
        #expect(try exchange.computers().isEmpty)
    }

    @Test func leavesOutADamagedEntryAndKeepsTheRest() throws {
        let computer = try computer()
        try exchange.share(computer)
        try computers.set(Data("?".utf8), for: UUID().uuidString)
        #expect(try exchange.computers() == [computer])
    }

    @Test func aKeychainThatCannotBeReadIsNotEmpty() throws {
        computers.failure = .failed(errSecInteractionNotAllowed)
        requests.failure = .failed(errSecInteractionNotAllowed)
        #expect(throws: KeychainError.self) { try exchange.computers() }
        #expect(throws: KeychainError.self) { try exchange.requests() }
        #expect(throws: KeychainError.self) { try exchange.share(computer()) }
    }

    @Test func aPhoneHasOneRequest() throws {
        let key = DevicePublicKey(P256.Signing.PrivateKey().publicKey)
        let other = PairingRequest(
            computer: UUID(),
            deviceName: "iPhone",
            key: DevicePublicKey(P256.Signing.PrivateKey().publicKey)
        )
        try exchange.send(other)
        try exchange.send(PairingRequest(computer: UUID(), deviceName: "iPhone", key: key))
        let second = PairingRequest(computer: UUID(), deviceName: "iPhone", key: key)
        try exchange.send(second)
        #expect(Set(try exchange.requests()) == [other, second])
        try exchange.withdrawRequest(of: key)
        #expect(try exchange.requests() == [other])
    }
}

private final class FakeSharedKeychain: SharedKeychainStoring {
    private struct State {
        var entries: [String: Data] = [:]
        var writes = 0
        var failure: KeychainError?
    }

    private let state = Mutex(State())

    var writes: Int { state.withLock { $0.writes } }
    var failure: KeychainError? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }

    func entries() throws(KeychainError) -> [String: Data] {
        if let failure { throw failure }
        return state.withLock { $0.entries }
    }

    func set(_ data: Data, for account: String) throws(KeychainError) {
        if let failure { throw failure }
        state.withLock {
            $0.entries[account] = data
            $0.writes += 1
        }
    }

    func remove(_ account: String) throws(KeychainError) {
        if let failure { throw failure }
        state.withLock { $0.entries[account] = nil }
    }
}
