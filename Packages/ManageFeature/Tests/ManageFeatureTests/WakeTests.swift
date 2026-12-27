import Foundation
import Network
import PluggedInCore
import Testing

@testable import ManageFeature

private struct FixedReachability: HostReachabilityChecking {
    let answer: HostReachability
    func reachability(of host: Host) async -> HostReachability { answer }
}

@MainActor
struct WakeModelTests {
    private func model(
        helper: Host? = .linux,
        chosen: Host.ID? = Host.linux.id,
        connector: ScriptedConnector,
        answer: HostReachability = .online
    ) throws -> WakeModel {
        var host = Host.mac
        host.wake = WakeSettings(macAddress: try #require(MACAddress("0a:1b:2c:3d:4e:5f")), helper: chosen)
        return WakeModel(
            host: host,
            helper: helper,
            connector: connector,
            reachability: FixedReachability(answer: answer),
            checkInterval: .zero,
            checks: 2
        )
    }

    @Test func sendsThroughTheHelper() async throws {
        let connector = ScriptedConnector([.success(output("pluggedin:done\n"))])
        let model = try model(connector: connector)
        await model.wake()
        #expect(connector.hosts == [.linux])
        #expect(model.state == .awake)
    }

    @Test func saysWhenThereIsNoAnswer() async throws {
        let model = try model(
            connector: ScriptedConnector([.success(output("pluggedin:done\n"))]),
            answer: .offline
        )
        await model.wake()
        #expect(model.state == .noAnswer)
    }

    @Test(arguments: ["", "pluggedin:unsupported\n"])
    func reportsAHelperThatCannotSend(_ answer: String) async throws {
        let model = try model(connector: ScriptedConnector([.success(output(answer))]))
        await model.wake()
        #expect(model.state == .idle)
        #expect(model.notice != nil)
    }

    @Test func ignoresAHelperTheOwnerDidNotChoose() async throws {
        let connector = ScriptedConnector()
        let model = try model(helper: .windows, connector: connector)
        await model.wake()
        #expect(model.helper == nil)
        #expect(connector.hosts.isEmpty)
    }
}

struct TCPReachabilityCheckerTests {
    private func host(_ address: String, _ port: UInt16) throws -> Host {
        Host(
            name: "Test",
            address: try #require(HostAddress(address)),
            port: try #require(NetworkPort(Int(port))),
            username: "test",
            platform: .linux
        )
    }

    @Test func findsAListeningPortAndNoticesWhenItIsGone() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { $0.start(queue: .global()) }
        let (states, continuation) = AsyncStream<NWListener.State>.makeStream()
        listener.stateUpdateHandler = { continuation.yield($0) }
        listener.start(queue: .global())
        for await state in states where state == .ready { break }
        let target = try host("127.0.0.1", #require(listener.port).rawValue)
        #expect(await TCPReachabilityChecker().reachability(of: target) == .online)

        listener.cancel()
        for await state in states where state == .cancelled { break }
        let start = ContinuousClock.now
        #expect(await TCPReachabilityChecker(timeout: .seconds(20)).reachability(of: target) == .offline)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    /// The address is reserved for documentation, so nothing answers.
    @Test func givesUpAfterTheTimeoutOrWhenCancelled() async throws {
        let target = try host("192.0.2.1", 22)
        let start = ContinuousClock.now
        #expect(
            await TCPReachabilityChecker(timeout: .milliseconds(200)).reachability(of: target) == .offline
        )
        let check = Task { await TCPReachabilityChecker(timeout: .seconds(60)).reachability(of: target) }
        try await Task.sleep(for: .milliseconds(100))
        check.cancel()
        #expect(await check.value == .offline)
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}
