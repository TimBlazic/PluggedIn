import PluggedInCore
import Testing

@testable import ManageFeature

@MainActor
struct PowerModelTests {
    private func model(_ host: Host = .mac, _ connector: ScriptedConnector) -> PowerModel {
        PowerModel(runner: HostRunner(host: host, connector: connector))
    }

    @Test(arguments: [
        ("filevault true\nversion 26.2\n", "unlock it over SSH from the same network"),
        ("filevault true\nversion 15.7\n", "Someone has to type it at the Mac."),
        ("filevault \nversion 26.0\n", "couldn't check FileVault"),
        ("", "couldn't check FileVault"),
    ])
    func warnsAboutFileVault(_ answer: String, _ warning: String) async {
        let model = model(.mac, ScriptedConnector([.success(output(answer))]))
        await model.ask(for: .restart)
        #expect(model.confirmation?.message.contains(warning) == true)
    }

    @Test func doesNotWarnWithoutFileVault() async {
        let model = model(.mac, ScriptedConnector([.success(output("filevault false\nversion 26.2\n"))]))
        await model.ask(for: .restart)
        #expect(model.confirmation?.message == "Every program closes, and unsaved work is lost.")
    }

    @Test(arguments: [Host.mac, .windows, .linux])
    func onlyAsksBeforeConfirmation(_ host: Host) async {
        let connector = ScriptedConnector()
        let model = model(host, connector)
        for action in PowerAction.allCases { await model.ask(for: action) }
        #expect(connector.commands.allSatisfy { $0 == host.platform.adapter.diskLockCommand })
        #expect(model.outcome == nil)
    }

    @Test func asksForThePasswordOnlyWhenNeeded() async {
        let connector = ScriptedConnector([
            .success(output("", error: "sudo: a password is required", exitStatus: 1)),
            .success(output("pluggedin:started\npluggedin:done\n")),
        ])
        let model = model(.linux, connector)
        await model.perform(.restart)
        #expect(model.needsPassword == .restart)
        #expect(model.outcome == nil)

        await model.perform(.restart, password: Secret("secret"))
        #expect(model.outcome == "Home server is restarting.")
        #expect(connector.commands.map(\.standardInput) == [nil, Secret("secret\n")])
    }

    @Test func neverClaimsSuccessWithoutAnAnswer() async {
        let model = model(.windows, ScriptedConnector([.success(output(""))]))
        await model.perform(.shutDown)
        #expect(model.outcome == nil)
        #expect(model.notice != nil)
    }

    @Test func aLostConnectionIsNormalAfterARestartButNotAfterALock() async {
        let lost = ScriptedConnector.Answer.failure(HostConnectionError.closed)
        let restart = model(.windows, ScriptedConnector([lost]))
        await restart.perform(.restart)
        #expect(restart.outcome?.contains("before Office PC confirmed") == true)
        #expect(restart.notice == nil)

        let lock = model(.windows, ScriptedConnector([lost]))
        await lock.perform(.lock)
        #expect(lock.outcome == nil)
        #expect(lock.notice != nil)
    }

    @Test func aFailureToConnectIsNotMistakenForARestart() async {
        let model = model(.windows, ScriptedConnector(connectError: HostConnectionError.timedOut))
        await model.perform(.restart)
        #expect(model.outcome == nil)
        #expect(model.notice != nil)
    }

    @Test func doesNotClaimAMacWithoutAPasswordIsLocked() async {
        let model = model(.mac, ScriptedConnector([.success(output("pluggedin:no-password\n"))]))
        await model.perform(.lock)
        #expect(model.outcome == nil)
        #expect(model.notice?.message.contains("doesn't ask for a password") == true)
    }
}
