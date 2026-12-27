import PluggedInCore
import Testing

@testable import ManageFeature

struct LinuxAdapterTests {
    private let adapter = LinuxAdapter()

    @Test func readsHealth() throws {
        let reading = try adapter.health(
            from: output(
                """
                before cpu  100 0 50 1000 50 0 0 0 0 0
                after cpu  120 0 55 1160 65 0 0 0 0 0
                MemTotal:       16000000 kB
                MemAvailable:   12000000 kB
                uptime 3600.25
                disk /dev/mapper/my disk 1000 300 600 34% /
                battery 57 Discharging
                """
            )
        )
        #expect(abs((reading.cpu?.value ?? 0) - 0.125) < 0.0001)
        #expect(reading.memory?.fraction == 0.25)
        #expect(reading.disk == Usage(total: 1000, free: 600, unit: 1024))
        #expect(reading.battery == Battery(percent: 57, isPluggedIn: false))
        #expect(reading.uptime == Uptime(seconds: 3600.25))
    }

    @Test func ignoresNonsense() throws {
        let reading = try adapter.health(
            from: output(
                """
                before cpu 9 9
                after cpu 1 1 1 1 1
                MemTotal: 10 kB
                MemAvailable: 99 kB
                uptime 1e300
                battery  Discharging
                disk /dev/a 100 40 60 40% /
                """
            )
        )
        #expect(reading.cpu == nil)
        #expect(reading.memory == nil)
        #expect(reading.uptime == nil)
        #expect(reading.battery == nil)
    }

    @Test func measuresProcessesBetweenTwoSamples() throws {
        let processes = try adapter.processes(
            from: output(
                """
                page 4096
                processors 4
                sample cpu 1000 0 0 0 0 0 0 0
                1 (systemd) S 0 1 1 0 -1 0 0 0 0 0 5 5 0 0 20 0 1 0 3 0 10
                70 (kworker/0:1) S 2 0 0 0 -1 0 0 0 0 0 5 5 0 0 20 0 1 0 9 0 0
                900 (web server) S 1 1 1 0 -1 0 0 0 0 0 40 10 0 0 20 0 1 0 5000 0 100
                sample cpu 1400 0 0 0 0 0 0 0
                1 (systemd) S 0 1 1 0 -1 0 0 0 0 0 5 5 0 0 20 0 1 0 3 0 10
                70 (kworker/0:1) S 2 0 0 0 -1 0 0 0 0 0 5 5 0 0 20 0 1 0 9 0 0
                900 (web server) S 1 1 1 0 -1 0 0 0 0 0 60 40 0 0 20 0 1 0 5000 0 100
                901 (a) S 1 (b)) S 1 1 1 0 -1 0 0 0 0 0 1 1 0 0 20 0 1 0 6000 0 1
                902 (half a li
                """
            )
        )
        #expect(processes.map(\.id) == [900, 901])
        #expect(processes[0].cpuPercent == 50)
        #expect(processes[0].memory == 409_600)
        #expect(processes[0].startMark == "5000")
        // A process that started between the samples has no usage yet, and its name can look like fields.
        #expect(processes[1].cpuPercent == nil)
        #expect(processes[1].name == "a) S 1 (b)")
        #expect(processes[1].startMark == "6000")
    }

    @Test(arguments: ["", "page 4096\nsample cpu 1 1 1 1 1\n", "sh: cannot open /proc/stat"])
    func rejectsOutputWithoutProcesses(_ text: String) {
        #expect(throws: ManageError.unexpectedOutput) { try adapter.processes(from: output(text)) }
    }

    @Test func comparesTheStartBeforeEndingAProcess() {
        let process = RemoteProcess(id: 900, startMark: "5000", name: "x", cpuPercent: nil, memory: nil)
        let text = adapter.endCommand(for: process, force: false, as: .account).text
        #expect(text.contains(#"[ "$1" != '5000' ]; then echo pluggedin:changed"#))
        #expect(text.contains("kill -TERM 900 "))
    }

    @Test func powerCommands() {
        #expect(adapter.powerCommand(for: .lock, as: .account).text.contains("lock-session \"$session\""))
        #expect(
            adapter.powerCommand(for: .sleep, as: .administratorWithoutPassword).text.contains(
                "systemctl --no-ask-password suspend"
            )
        )
        #expect(
            adapter.powerCommand(for: .restart, as: .administratorWithoutPassword).text.contains(
                "systemctl --no-ask-password reboot"
            )
        )
        #expect(
            adapter.powerCommand(for: .shutDown, as: .administratorWithoutPassword).text.contains(
                "systemctl --no-ask-password poweroff"
            )
        )
    }
}
