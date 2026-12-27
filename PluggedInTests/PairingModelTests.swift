import PluggedInCore
import Testing

@testable import PluggedIn

struct PairingModelTests {
    private let app = AppModel(dependencies: .demo(hosts: []))
    private let fingerprint = "SHA256:47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU"

    private func code(name: String = "Mini", screen: String = "") -> String {
        let fingerprint = "SHA256%3A47DEQpj8HBSa%2B%2FTImW%2B5JCeuQeRkm5NMpJWZG3hSuFU"
        return
            "pluggedin://pair?v=1&name=\(name)&addr=mini.example.ts.net&user=ana&os=macos\(screen)&fp=\(fingerprint)"
    }

    @Test func aScannedCodeAsksForThePassword() throws {
        let model = PairingModel(app: app)
        model.path = [.scan]

        model.scanned(code())
        model.scanned(code())

        #expect(model.path.count == 2)
        guard case .password(let host, let fingerprints) = model.path.last else {
            Issue.record("Expected the password page")
            return
        }
        #expect(host.name == "Mini")
        #expect(fingerprints.map(\.description) == [fingerprint])
    }

    @Test func anotherQRCodeIsExplained() {
        let model = PairingModel(app: app)
        model.path = [.scan]
        model.scanned("https://example.com")
        #expect(model.problem == .notACode)
        #expect(model.path == [.scan])
    }

    @Test func scanningAKnownComputerKeepsItsIdentityAndSettings() async throws {
        var known = try PairingCode(scanned: code(screen: "&screen=vnc:5900")).host
        known.name = "My Mini"
        try await app.save(known)
        let model = PairingModel(app: app)
        model.path = [.scan]

        model.scanned(code())

        guard case .password(let host, _) = model.path.last else {
            Issue.record("Expected the password page")
            return
        }
        #expect(host == known)
    }

    @Test func aTypedAddressIsComparedBeforeThePasswordIsAsked() async throws {
        let host = Host.samples[0]
        let model = PairingModel(app: app)
        model.path = [.type]

        model.check(host)
        try await wait { !model.isWorking }

        let key = try await app.dependencies.pairing.hostKey(of: host)
        #expect(model.path.last == .compare(host, key.fingerprint))

        model.confirm(key.fingerprint, of: host)
        model.pair(host, expecting: [key.fingerprint], password: Secret("test"))
        try await wait { !model.isWorking }
        #expect(model.path == [.done(host)])
        #expect(app.hosts == [host])
    }

    @Test func aFingerprintIsGroupedWithoutLosingACharacter() throws {
        let text = "SHA256:ryvb4aqbbsHireHWlPQfxxqDHQJo6YkVYhE9imKt0b8"
        let grouped = try #require(HostKeyFingerprint(text)).grouped
        #expect(grouped.hasPrefix("ryvb 4aqb bsHi\nreHW"))
        #expect("SHA256:" + grouped.filter { !$0.isWhitespace } == text)
    }

    @Test func aDifferentComputerIsNotAdded() async throws {
        let host = Host.samples[0]
        let expected = try #require(HostKeyFingerprint(fingerprint))
        let model = PairingModel(app: app)
        model.path = [.password(host, [expected])]

        model.pair(host, expecting: [expected], password: Secret("test"))
        try await wait { !model.isWorking }

        #expect(model.problem == .differentIdentity)
        #expect(app.hosts.isEmpty)
    }

    @Test func aComputerThatCannotBeSavedIsNotTrusted() async throws {
        var dependencies = AppDependencies.demo(hosts: [])
        dependencies.hosts = FullRepository()
        let app = AppModel(dependencies: dependencies)
        let host = Host.samples[0]
        let key = try await dependencies.pairing.hostKey(of: host)
        try await dependencies.trust.pin([key.fingerprint], for: host.id)

        await #expect(throws: NotAvailableError.self) {
            try await app.pair(host, expecting: [key.fingerprint], password: Secret("test"))
        }
        #expect(await !app.isPaired(host))
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }
}

private struct FullRepository: HostRepository {
    func hosts() async throws -> [Host] { [] }
    func save(_ host: Host) async throws { throw NotAvailableError() }
    func delete(_ id: Host.ID) async throws {}
}
