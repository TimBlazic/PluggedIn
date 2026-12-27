import ManageFeature
import PluggedInCore
import Testing

@testable import PluggedIn

struct HomeModelTests {
    @Test func showsWhatEachComputerSays() async throws {
        let app = AppModel(dependencies: .demo())
        try await app.load()
        let home = HomeModel(app: app)
        #expect(app.hosts.allSatisfy { home.status(of: $0) == .checking })

        await home.refresh()

        let laptop = try #require(app.hosts.first { $0.shownMachine == .macBook })
        guard case .on(let vitals) = home.status(of: laptop) else {
            Issue.record("The laptop should be on")
            return
        }
        #expect(vitals.battery == 0.82)
        #expect(home.status(of: .asleep) == .asleep)
        #expect(home.hosts.last == .asleep)
    }

    @Test func aComputerThatCannotBeWokenIsUnreachable() async throws {
        var host = Host.asleep
        host.wake = nil
        let app = AppModel(dependencies: .demo(hosts: [host]))
        try await app.load()
        let home = HomeModel(app: app)
        await home.refresh()
        #expect(home.status(of: host) == .unreachable)
    }

    @Test func doesNotLogInToAnUnpairedComputer() async throws {
        let connector = FakeHostConnector()
        var dependencies = AppDependencies.demo(hosts: [.samples[0]])
        dependencies.trust = InMemoryTrustStore()
        dependencies.sessions = SessionPool(connector: connector)
        let app = AppModel(dependencies: dependencies)
        try await app.load()
        let home = HomeModel(app: app)
        await home.refresh()
        #expect(home.status(of: .samples[0]) == .unpaired)
        #expect(connector.openedSessions.isEmpty)
    }

    @Test func staysWakingUntilItAnswers() async throws {
        let app = AppModel(dependencies: .demo())
        try await app.load()
        let home = HomeModel(app: app)
        await home.refresh()
        await home.wake(.asleep)
        await home.refresh()
        #expect(home.status(of: .asleep) == .waking)
        #expect(home.notice == nil)
    }

    @Test func fallsBackToAsleepWhenTheHelperFails() async throws {
        var dependencies = AppDependencies.demo()
        dependencies.sessions = SessionPool(
            connector: FakeHostConnector { _, _ in throw HostConnectionError.unreachable }
        )
        let app = AppModel(dependencies: dependencies)
        try await app.load()
        let home = HomeModel(app: app)
        await home.wake(.asleep)
        #expect(home.status(of: .asleep) == .asleep)
        #expect(home.notice != nil)
    }

    @Test func onlyAHeavyLoadCountsAsBusy() {
        #expect(HostStatus.on(HostVitals(processor: 0.92)).isBusy)
        #expect(!HostStatus.on(HostVitals(processor: 0.4)).isBusy)
        #expect(!HostStatus.on(HostVitals()).isBusy)
    }
}
