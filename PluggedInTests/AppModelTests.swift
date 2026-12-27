import PluggedInCore
import Testing

@testable import PluggedIn

struct AppModelTests {
    @Test func deletingAComputerForgetsItsSecrets() async throws {
        let model = AppModel(dependencies: .demo())
        try await model.load()
        let host = try #require(model.hosts.first)
        let key = try await model.dependencies.pairing.hostKey(of: host)
        try await model.dependencies.trust.pin([key.fingerprint], for: host.id)
        try await model.dependencies.credentials.setScreenCredential(
            ScreenCredential(password: Secret("secret")),
            for: host.id
        )

        try await model.delete(host)

        #expect(!model.hosts.contains(host))
        #expect(try await !model.dependencies.trust.isPaired(host.id))
        #expect(try await model.dependencies.credentials.screenCredential(for: host.id) == nil)
    }

    @Test func pairingAgainForgetsTheScreenPassword() async throws {
        let model = AppModel(dependencies: .demo())
        try await model.load()
        let host = try #require(model.hosts.first)
        try await model.dependencies.credentials.setScreenCredential(
            ScreenCredential(password: Secret("secret")),
            for: host.id
        )
        let key = try await model.dependencies.pairing.hostKey(of: host)

        try await model.pair(host, expecting: [key.fingerprint], password: Secret("password"))

        #expect(try await model.dependencies.trust.isPaired(host.id))
        #expect(try await model.dependencies.credentials.screenCredential(for: host.id) == nil)
    }

    @Test func theOwnersPictureWinsUntilTheyGoBackToAutomatic() async throws {
        let model = AppModel(dependencies: .demo())
        try await model.load()
        let host = try #require(model.hosts.first { $0.machine != nil })

        try await model.choosePicture(.nas, for: host.id)
        #expect(model.hosts.first { $0.id == host.id }?.shownMachine == .nas)

        try await model.choosePicture(nil, for: host.id)
        #expect(model.hosts.first { $0.id == host.id } == host)
    }

    @Test func keepsTheComputerWhenItsIdentityCannotBeForgotten() async throws {
        var dependencies = AppDependencies.demo()
        dependencies.trust = StubbornTrustStore()
        let model = AppModel(dependencies: dependencies)
        try await model.load()
        let host = try #require(model.hosts.first)

        await #expect(throws: NotAvailableError.self) { try await model.delete(host) }

        try await model.load()
        #expect(model.hosts.contains(host))
    }
}

private struct StubbornTrustStore: HostTrustStore {
    func verify(_ key: HostKey, for host: Host.ID) async throws {}
    func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) async throws {}
    func isPaired(_ host: Host.ID) async throws -> Bool { true }
    func removePins(for host: Host.ID) async throws { throw NotAvailableError() }
}
