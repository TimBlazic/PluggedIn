import PluggedInCore
import Testing

@testable import ManageFeature

@MainActor
struct HealthModelTests {
    @Test func stopsReadingWhenCancelled() async throws {
        let connector = FakeHostConnector(handler: ManageDemo.respond)
        let model = HealthModel(runner: HostRunner(host: .mac, connector: connector))
        let watching = Task { await model.watch(every: .milliseconds(5)) }
        while connector.openedSessions.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        watching.cancel()
        await watching.value
        let count = connector.openedSessions.count
        try await Task.sleep(for: .milliseconds(50))
        #expect(connector.openedSessions.count == count)
        #expect(model.reading != nil)
    }

    @Test func stopsAtAProblem() async {
        let connector = ScriptedConnector()
        let model = HealthModel(runner: HostRunner(host: .mac, connector: connector))
        await model.watch(every: .zero)
        #expect(connector.commands.count == 1)
        #expect(model.problem != nil)
    }

    @Test(arguments: [Host.mac, .windows, .linux])
    func demoAnswersAreReadable(_ host: Host) throws {
        let system = host.platform.adapter
        #expect(throws: Never.self) {
            try system.health(from: ManageDemo.respond(host, system.healthCommand))
        }
        #expect(try system.processes(from: ManageDemo.respond(host, system.processListCommand)).count == 4)
    }
}
