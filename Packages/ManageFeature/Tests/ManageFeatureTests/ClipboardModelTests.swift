import PluggedInCore
import Testing

@testable import ManageFeature

@MainActor
struct ClipboardModelTests {
    private final class Phone {
        var text: String?
    }

    private let phone = Phone()

    private func model(_ host: Host = .mac, _ connector: ScriptedConnector) -> ClipboardModel {
        ClipboardModel(runner: HostRunner(host: host, connector: connector)) { [phone] in phone.text = $0 }
    }

    @Test func copiesTheTextExactly() async {
        let text = "  čšž 👍\nsecond line\n"
        let model = model(.mac, ScriptedConnector([.success(output(text))]))
        await model.copyFromComputer()
        #expect(phone.text == text)
        #expect(model.outcome == .copied)
    }

    @Test func leavesThePhoneAloneWhenThereIsNoText() async {
        let model = model(.mac, ScriptedConnector([.success(output(""))]))
        await model.copyFromComputer()
        #expect(phone.text == nil)
        #expect(model.outcome == nil)
        #expect(model.notice?.message.contains("no text") == true)
    }

    /// Other users of the computer can see arguments, and the text may be a password.
    @Test(arguments: [Host.mac, .linux])
    func sendsTheTextOnlyThroughStandardInput(_ host: Host) async throws {
        let connector = ScriptedConnector([.success(output(""))])
        let model = model(host, connector)
        await model.send("hunter2")
        #expect(model.outcome == .sent)
        let command = try #require(connector.commands.first)
        #expect(command.standardInput == Secret("hunter2"))
        guard case .script(let script) = command.body else { return #expect(Bool(false)) }
        #expect(!script.contains("hunter2"))
    }

    @Test func refusesWhatItCannotSend() async {
        let connector = ScriptedConnector()
        let model = model(.mac, connector)
        for text in [nil, "", String(repeating: "a", count: ClipboardCommands.maximumLength + 1)] {
            model.notice = nil
            await model.send(text)
            #expect(model.notice != nil)
        }
        #expect(connector.commands.isEmpty)
        #expect(model.outcome == nil)
    }

    @Test func explainsAComputerWithoutAClipboardTool() async {
        let missing = output("", exitStatus: ClipboardCommands.missingToolStatus)
        let model = model(.linux, ScriptedConnector([.success(missing)]))
        await model.copyFromComputer()
        #expect(model.notice?.message.contains("wl-clipboard or xclip") == true)
        #expect(phone.text == nil)
    }

    @Test func isHiddenOnWindows() {
        #expect(!model(.windows, ScriptedConnector()).isAvailable)
        #expect(model(.linux, ScriptedConnector()).isAvailable)
    }
}
