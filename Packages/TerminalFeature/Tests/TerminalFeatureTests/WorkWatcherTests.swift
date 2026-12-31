import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import TerminalFeature

@MainActor
struct WorkWatcherTests {
    private let connector = ScriptedConnector()
    private let notices = FakeNotices()
    private let time = FakeTime()
    private let host = Host.samples[0]
    private let kept = KeptTerminal(keeper: .screen)
    private let watcher: WorkWatcher

    init() {
        watcher = WorkWatcher(
            connector: connector,
            notices: notices,
            makeTime: { [time] in time },
            sleep: { _ in try await Task.sleep(for: .milliseconds(5)) }
        )
    }

    private func answer(looking: String, waiting: @escaping @Sendable () async throws -> String) {
        connector.answer { script in script.contains("while") ? try await waiting() : looking }
    }

    @Test func tellsWhenACommandFinishes() async throws {
        answer(looking: "busy\n/usr/bin/make --password=secret\n") { "finished\n" }
        #expect(await watcher.watch(kept, on: host) == .watching)
        try await eventually { !notices.posted.isEmpty }
        let expected = Notice(title: "make finished", text: "On \(host.name)", host: host.id)
        #expect(notices.posted == [expected])
        try await eventually { watcher.programs.isEmpty && time.ends == 1 }
    }

    @Test func tellsWhenAnAgentWaits() async throws {
        answer(looking: "busy\nclaude\n") { "waiting\n" }
        #expect(await watcher.watch(kept, on: host) == .watching)
        try await eventually { notices.posted.map(\.title) == ["claude is waiting for you"] }
    }

    @Test func saysWhenNothingRuns() async {
        answer(looking: "") { "finished\n" }
        #expect(await watcher.watch(kept, on: host) == .nothingRuns)
        #expect(watcher.programs.isEmpty)
    }

    @Test func doesNotWatchWithoutPermission() async {
        notices.isOn = false
        #expect(await watcher.watch(kept, on: host) == .notAllowed)
        #expect(connector.attempts == 0)
    }

    @Test func aLostConnectionIsSaidOnceAndCheckedAgainWhenTheOwnerIsBack() async throws {
        let isLost = Mutex(true)
        answer(looking: "busy\nmake\n") {
            if isLost.withLock({ $0 }) { throw HostConnectionError.closed }
            return "finished\n"
        }
        watcher.isAppReady = false
        #expect(await watcher.watch(kept, on: host) == .watching)
        try await eventually { !notices.posted.isEmpty }
        try await settle()
        #expect(notices.posted.map(\.title) == ["No longer watching make"])
        #expect(connector.attempts == 2, "Connecting may ask for Face ID, so it waits for the owner")

        isLost.withLock { $0 = false }
        watcher.isAppReady = true
        try await eventually { notices.posted.last?.title == "make finished" }
    }

    @Test func saysWhenTheSystemStopsIt() async throws {
        answer(looking: "busy\nmake\n") {
            try await Task.sleep(for: .seconds(60))
            return ""
        }
        #expect(await watcher.watch(kept, on: host) == .watching)
        try await eventually { time.expired != nil }
        time.expired?()
        time.expired?()
        try await settle()
        #expect(notices.posted.map(\.title) == ["No longer watching make"])
        watcher.stopWatching(host)
    }

    @Test func aStoppedWatchSaysNothing() async throws {
        answer(looking: "busy\nmake\n") {
            try await Task.sleep(for: .milliseconds(50))
            return "finished\n"
        }
        #expect(await watcher.watch(kept, on: host) == .watching)
        watcher.stopWatching(host)
        try await settle()
        #expect(notices.posted.isEmpty && watcher.programs.isEmpty)
    }
}

@MainActor
private final class FakeNotices: NoticePosting {
    var isOn = true
    private(set) var posted: [Notice] = []

    func isAllowed() async -> Bool { isOn }
    func post(_ notice: Notice) async { posted.append(notice) }
}

@MainActor
private final class FakeTime: BackgroundTime {
    private(set) var expired: (@MainActor () -> Void)?
    private(set) var ends = 0

    func begin(title: String, subtitle: String, expired: @escaping @MainActor () -> Void) async {
        self.expired = expired
    }

    func end() { ends += 1 }
}
