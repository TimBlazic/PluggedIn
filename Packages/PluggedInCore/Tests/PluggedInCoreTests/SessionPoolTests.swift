import Testing

@testable import PluggedInCore

struct SessionPoolTests {
    private let connector = FakeHostConnector()
    private let host = Host.samples[0]

    @Test func featuresShareASession() async throws {
        let pool = SessionPool(connector: connector)
        async let first = pool.connect(to: host)
        async let second = pool.connect(to: host)
        _ = try await (first, second)
        #expect(connector.openedSessions.count == 1)
    }

    @Test func reconnectsAfterTheConnectionEnds() async throws {
        let pool = SessionPool(connector: connector)
        try await pool.connect(to: host).close()
        try await eventually {
            _ = try await pool.connect(to: host)
            return connector.openedSessions.count == 2
        }
    }

    @Test func changedDetailsReplaceTheSession() async throws {
        let pool = SessionPool(connector: connector)
        _ = try await pool.connect(to: host)
        var moved = host
        moved.username = "someone-else"
        _ = try await pool.connect(to: moved)
        #expect(connector.openedSessions.count == 2)
        try await eventually { connector.openedSessions[0].isClosed }
        #expect(!connector.openedSessions[1].isClosed)
    }

    @Test func disconnectAllClosesEverySession() async throws {
        let pool = SessionPool(connector: connector)
        for host in Host.samples { _ = try await pool.connect(to: host) }
        await pool.disconnectAll()
        try await eventually { connector.openedSessions.allSatisfy(\.isClosed) }
    }

    @Test func failedAttemptsAreNotKept() async throws {
        let failing = FailsOnce(then: connector)
        let pool = SessionPool(connector: failing)
        await #expect(throws: HostConnectionError.unreachable) { try await pool.connect(to: host) }
        _ = try await pool.connect(to: host)
    }

    private func eventually(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The condition never became true")
    }
}

private actor FailsOnce: HostConnecting {
    private let next: any HostConnecting
    private var hasFailed = false

    init(then next: any HostConnecting) {
        self.next = next
    }

    func connect(to host: Host) async throws -> any HostSession {
        guard hasFailed else {
            hasFailed = true
            throw HostConnectionError.unreachable
        }
        return try await next.connect(to: host)
    }
}
