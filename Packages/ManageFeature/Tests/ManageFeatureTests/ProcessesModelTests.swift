import PluggedInCore
import Testing

@testable import ManageFeature

@MainActor
struct ProcessesModelTests {
    private func model(_ host: Host = .mac, _ connector: ScriptedConnector) -> ProcessesModel {
        ProcessesModel(runner: HostRunner(host: host, connector: connector))
    }

    private let request = ProcessesModel.EndRequest(process: aProcess, force: false)

    @Test func searchesAndSorts() async {
        let list = """
            10 Fri Dec 11 22:13:59 2026 1.0 300 /bin/beta
            20 Fri Dec 11 22:13:59 2026 9.0 100 /bin/alpha
            30 Fri Dec 11 22:13:59 2026 1.0 200 /bin/alpine
            """
        let model = model(.mac, ScriptedConnector([.success(output(list))]))
        await model.refresh()
        #expect(model.visible.map(\.id) == [20, 30, 10])
        model.order = .memory
        #expect(model.visible.map(\.id) == [10, 30, 20])
        model.search = "ALP"
        model.order = .name
        #expect(model.visible.map(\.id) == [20, 30])
        model.search = "10"
        #expect(model.visible.map(\.id) == [10])
    }

    @Test func reportsAReusedNumber() async {
        let model = model(.mac, ScriptedConnector([.success(output("pluggedin:changed\n"))]))
        await model.end(request)
        #expect(model.notice?.message.contains("Nothing was closed") == true)
    }

    @Test func triesAsAdministratorOnlyWhenDenied() async {
        let connector = ScriptedConnector([
            .success(output("pluggedin:denied\n")),
            .success(output("", error: "sudo: a password is required", exitStatus: 1)),
            .success(output("pluggedin:started\npluggedin:done\n")),
        ])
        let model = model(.linux, connector)
        await model.end(request)
        #expect(model.needsPassword == request)

        await model.end(request, password: Secret("secret"))
        #expect(model.notice == nil)
        #expect(connector.commands.prefix(3).map(\.standardInput) == [nil, nil, Secret("secret\n")])
        // Each attempt compares the start again.
        #expect(connector.commands.prefix(3).allSatisfy { $0.text.contains("22:13:59") })
    }

    @Test func windowsHasNoPasswordToAskFor() async {
        let connector = ScriptedConnector([.success(output("pluggedin:denied\n"))])
        let model = model(.windows, connector)
        await model.end(request)
        #expect(model.needsPassword == nil)
        #expect(model.notice?.message.contains("isn't allowed") == true)
    }

    @Test func explainsAChangedIdentityWithoutARetry() async throws {
        let key = HostKey(wireFormat: .init([1])).fingerprint
        let model = model(.mac, ScriptedConnector(connectError: HostTrustError.keyChanged(presented: key)))
        await model.refresh()
        let problem = try #require(model.problem)
        #expect(!problem.canRetry)
        #expect(problem.title == "This computer's identity changed")
    }
}
