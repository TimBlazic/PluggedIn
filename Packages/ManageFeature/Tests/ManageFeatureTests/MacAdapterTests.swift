import PluggedInCore
import Testing

@testable import ManageFeature

struct MacAdapterTests {
    private let adapter = MacAdapter()

    @Test func readsHealth() throws {
        let reading = try adapter.health(
            from: output(
                """
                CPU usage: 26.0% user, 24.30% sys, 49.70% idle\u{20}
                memory 25769803776
                Mach Virtual Memory Statistics: (page size of 16384 bytes)
                Pages free:                                    10401.
                Pages wired down:                             340659.
                Pages purgeable:                               14460.
                "Translation faults":                    15692174645.
                Anonymous pages:                              574343.
                Pages stored in compressor:                   786927.
                Pages occupied by compressor:                 352467.
                disk /dev/disk3s5     971350180 762304272 165934216    83%    /System/Volumes/Data
                boot { sec = 1797023639, usec = 502380 } Fri Dec 11 22:13:59 2026
                now 1797027239
                 -InternalBattery-0 (id=23003235)\t100%; discharging; 5:25 remaining present: true
                """
            )
        )
        #expect(abs((reading.cpu?.value ?? 0) - 0.503) < 0.0001)
        #expect(reading.memory == Usage(used: 1_253_009 * 16384, total: 25_769_803_776))
        #expect(reading.disk == Usage(total: 971_350_180, free: 165_934_216, unit: 1024))
        #expect(reading.battery == Battery(percent: 100, isPluggedIn: false))
        #expect(reading.uptime == Uptime(seconds: 3600))
    }

    @Test func toleratesMissingParts() throws {
        let reading = try adapter.health(
            from: output("memory 8\nboot \nnow x\nnow 5\ndisk a b c 9%\ndisk /dev/a 100 40 60 40% /\n")
        )
        #expect(reading.disk?.used == Int64(40 * 1024))
        #expect(reading.memory == nil)
        #expect(reading.uptime == nil)
        #expect(reading.battery == nil)
    }

    @Test(arguments: [
        "", "zsh: command not found: top\n", "disk /dev/a 9223372036854775807 0 9223372036854775807 0% /",
    ])
    func rejectsOutputWithoutReadings(_ text: String) {
        #expect(throws: ManageError.unexpectedOutput) { try adapter.health(from: output(text)) }
    }

    @Test func readsProcesses() throws {
        let processes = try adapter.processes(
            from: output(
                """
                    1 Fri Dec 11 22:13:59 2026       1.1  18432 /sbin/launchd
                  335 Fri Dec 11 22:14:24 2026       2.6  27072 /usr/libexec/logd
                12345 Sat Dec  5 09:01:02 2026     101.3   5088 /Applications/My App.app/Contents/MacOS/My App
                garbage
                """
            )
        )
        #expect(processes.map(\.name) == ["logd", "My App"])
        #expect(processes[1].startMark == "Sat Dec 5 09:01:02 2026")
        #expect(processes[1].cpuPercent == 101.3)
        #expect(processes[1].memory == Int64(5088 * 1024))
    }

    @Test func comparesTheStartBeforeEndingAProcess() {
        let quit = adapter.endCommand(for: aProcess, force: false, as: .account).text
        #expect(quit.contains("!= 'Fri Dec 11 22:13:59 2026' ]; then echo pluggedin:changed"))
        #expect(quit.contains("kill -TERM 512 "))
        #expect(adapter.endCommand(for: aProcess, force: true, as: .account).text.contains("kill -KILL 512 "))
    }

    @Test func locksOnlyIfThePasswordIsAskedRightAway() {
        let lock = adapter.powerCommand(for: .lock, as: .account).text
        #expect(lock.contains(#"*"delay is immediate"*) pmset displaysleepnow"#))
        #expect(lock.ranges(of: "pmset").count == 1)
    }

    @Test func powerCommands() {
        #expect(adapter.powerCommand(for: .sleep, as: .account).text.contains("pmset sleepnow"))
        #expect(
            adapter.powerCommand(for: .restart, as: .administratorWithoutPassword).text.contains(
                "shutdown -r now"
            )
        )
        #expect(
            adapter.powerCommand(for: .shutDown, as: .administratorWithoutPassword).text.contains(
                "shutdown -h now"
            )
        )
    }
}
