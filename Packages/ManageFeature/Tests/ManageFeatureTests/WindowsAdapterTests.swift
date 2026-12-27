import PluggedInCore
import Testing

@testable import ManageFeature

struct WindowsAdapterTests {
    private let adapter = WindowsAdapter()

    @Test func readsHealth() throws {
        let reading = try adapter.health(
            from: output(
                """
                {"cpu":23,"memoryTotal":16000000,"memoryFree":4000000,"uptime":95400,"diskTotal":1000,"diskFree":250,\
                "battery":80,"batteryStatus":2}\r

                """
            )
        )
        #expect(reading.cpu?.value == 0.23)
        #expect(reading.memory?.fraction == 0.75)
        #expect(reading.disk == Usage(used: 750, total: 1000))
        #expect(reading.battery == Battery(percent: 80, isPluggedIn: true))
        #expect(reading.uptime == Uptime(seconds: 95400))
    }

    @Test func showsWhatALimitedAccountCanRead() throws {
        let reading = try adapter.health(from: output(#"{"diskTotal":1000,"diskFree":250,"cpu":null}"#))
        #expect(reading.cpu == nil)
        #expect(reading.disk != nil)
    }

    @Test(arguments: ["", "{}", "Zugriff verweigert", #"{"cpu":"viel"}"#])
    func rejectsOddHealth(_ text: String) {
        #expect(throws: ManageError.unexpectedOutput) { try adapter.health(from: output(text)) }
    }

    @Test func readsProcesses() throws {
        let processes = try adapter.processes(
            from: output(
                #"{"processes":[{"memory":1024,"id":88,"name":"Čas \"x\".exe","cpu":null,"start":"134112345678901234"}]}"#
            )
        )
        #expect(processes.map(\.name) == ["Čas \"x\".exe"])
        #expect(processes[0].startMark == "134112345678901234")
        #expect(processes[0].cpuPercent == nil)
    }

    /// The start mark comes from the computer, so it must not be able to add to the script.
    @Test func quotesTheStartMark() {
        let process = RemoteProcess(
            id: 88,
            startMark: "1';Restart-Computer;'",
            name: "",
            cpuPercent: nil,
            memory: nil
        )
        #expect(
            adapter.endCommand(for: process, force: true, as: .account).text.contains(
                "'1'';Restart-Computer;'''"
            )
        )
    }

    @Test func powerCommands() {
        #expect(adapter.powerCommand(for: .restart, as: .account).text.hasPrefix("shutdown.exe /r /t 5;"))
        #expect(adapter.powerCommand(for: .shutDown, as: .account).text.hasPrefix("shutdown.exe /s /t 5;"))
        #expect(
            adapter.powerCommand(for: .sleep, as: .account).text.contains(
                "SetSuspendState('Suspend',$false,$false)"
            )
        )
        #expect(adapter.powerCommand(for: .lock, as: .account).text.contains("WTSDisconnectSession"))
    }

    /// Windows cuts off command lines that are too long, and the encoder refuses them.
    @Test func everyScriptFitsACommandLine() throws {
        let mac = try #require(MACAddress("ff:ff:ff:ff:ff:ff"))
        let process = RemoteProcess(
            id: .max,
            startMark: "134112345678901234",
            name: "",
            cpuPercent: nil,
            memory: nil
        )
        let commands =
            [
                adapter.healthCommand, adapter.processListCommand, adapter.wakeCommand(for: mac),
                adapter.endCommand(for: process, force: true, as: .account),
            ] + PowerAction.allCases.map { adapter.powerCommand(for: $0, as: .account) }
        for command in commands {
            #expect(throws: Never.self) {
                try CommandLineEncoder(platform: .windows).commandLine(for: command)
            }
        }
    }

    @Test func readsErrorsWrittenAsXML() {
        let text = """
            #< CLIXML\r
            <Objs Version="1.1.0.1"><Obj S="progress"><MS><S N="x">no</S></MS></Obj>\
            <S S="Error">A &lt;b&gt; &amp;amp;_x000D__x000A_</S><S S="Error">next</S></Objs>
            """
        #expect(PowerShellErrors.plainText(text) == "A <b> &amp;\r\nnext")
        #expect(PowerShellErrors.plainText("plain") == "plain")
    }
}
