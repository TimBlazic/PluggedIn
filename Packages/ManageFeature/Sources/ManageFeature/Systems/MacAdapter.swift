import Foundation
import PluggedInCore

struct MacAdapter: SystemAdapter {
    let canAskToQuit = true

    // MARK: Health

    /// `top` takes two samples because its first one covers the time since the Mac started.
    let healthCommand = RemoteCommand(
        script: UnixScripts.prelude + """
            top -l 2 -n 0 -s 1 | grep '^CPU usage' | tail -n 1
            echo "memory $(sysctl -n hw.memsize)"
            vm_stat
            echo "disk $( { df -kP /System/Volumes/Data 2>/dev/null || df -kP /; } | tail -n 1)"
            echo "boot $(sysctl -n kern.boottime)"
            echo "now $(date +%s)"
            pmset -g batt | grep InternalBattery
            exit 0
            """
    )

    func health(from result: CommandResult) throws -> HealthReading {
        var reading = HealthReading()
        var pages: [Substring: Int64] = [:]
        var pageSize: Int64?
        var memoryTotal: Int64?
        var boot: Double?
        var now: Double?

        for line in result.lines {
            if let match = line.firstMatch(of: #/^CPU usage: .* ([0-9.]+)% idle/#), let idle = Double(match.1)
            {
                reading.cpu = Fraction(1 - idle / 100)
            } else if let match = line.firstMatch(of: #/^Mach Virtual Memory.*page size of ([0-9]+) bytes/#) {
                pageSize = Int64(match.1)
            } else if let match = line.firstMatch(of: #/^"?([A-Z][^:"]+)"?: +([0-9]+)\.$/#) {
                pages[match.1] = Int64(match.2)
            } else if let value = line.value(after: "memory ") {
                memoryTotal = Int64(value)
            } else if let value = line.value(after: "disk ") {
                reading.disk = UnixScripts.diskUsage(fromLine: value)
            } else if let match = line.firstMatch(of: #/^boot \{ sec = ([0-9]+),/#) {
                boot = Double(match.1)
            } else if let value = line.value(after: "now ") {
                now = Double(value)
            } else if line.contains("InternalBattery") {
                reading.battery = battery(from: line)
            }
        }
        if let boot, let now { reading.uptime = Uptime(seconds: now - boot) }
        if let memoryTotal, let pageSize {
            reading.memory = memory(total: memoryTotal, pageSize: pageSize, pages: pages)
        }
        return try reading.checked()
    }

    /// Counts what Activity Monitor calls used: app memory, wired and compressed.
    private func memory(total: Int64, pageSize: Int64, pages: [Substring: Int64]) -> Usage? {
        guard let anonymous = pages["Anonymous pages"], let wired = pages["Pages wired down"],
            let compressed = pages["Pages occupied by compressor"]
        else { return nil }
        let purgeable = pages["Pages purgeable"] ?? 0
        let used =
            (Double(anonymous) - Double(purgeable) + Double(wired) + Double(compressed)) * Double(pageSize)
        return Int64(exactly: used.rounded()).flatMap { Usage(used: min($0, total), total: total) }
    }

    private func battery(from line: Substring) -> Battery? {
        guard let match = line.firstMatch(of: #/([0-9]{1,3})%; ([^;]+)/#), let percent = Double(match.1)
        else {
            return nil
        }
        return Battery(percent: percent, isPluggedIn: match.2 != "discharging")
    }

    // MARK: Processes

    let processListCommand = RemoteCommand(
        script: UnixScripts.prelude + "ps -axo pid=,lstart=,pcpu=,rss=,comm="
    )

    func processes(from result: CommandResult) throws -> [RemoteProcess] {
        let processes = result.lines.compactMap { line -> RemoteProcess? in
            let words = line.split(separator: " ", maxSplits: 8)
            guard words.count == 9, let id = Int(words[0]), id > 1, let cpu = Double(words[6]) else {
                return nil
            }
            let path = words[8].trimmingCharacters(in: .whitespaces)
            return RemoteProcess(
                id: id,
                startMark: words[1...5].joined(separator: " "),
                name: path.split(separator: "/").last.map(String.init) ?? path,
                cpuPercent: cpu,
                memory: Int64(words[7])?.scaled(by: 1024)
            )
        }
        guard !processes.isEmpty else { throw ManageError.unexpectedOutput }
        return processes
    }

    func endCommand(for process: RemoteProcess, force: Bool, as privilege: Privilege) -> RemoteCommand {
        UnixScripts.command(
            """
            set -- $(ps -o lstart= -p \(process.id))
            if [ -z "$*" ]; then echo \(Reply.gone.line)
            elif [ "$*" != \(ShellQuoting.posix(process.startMark)) ]; then echo \(Reply.changed.line)
            elif kill -\(UnixScripts.signal(force)) \(process.id) 2>/dev/null; then echo \(Reply.done.line)
            elif ps -p \(process.id) >/dev/null; then echo \(Reply.denied.line)
            else echo \(Reply.gone.line)
            fi
            """,
            as: privilege
        )
    }

    // MARK: Power

    func initialPrivilege(for action: PowerAction) -> Privilege {
        switch action {
        case .lock, .sleep: .account
        case .restart, .shutDown: .administratorWithoutPassword
        }
    }

    func powerCommand(for action: PowerAction, as privilege: Privilege) -> RemoteCommand {
        let body =
            switch action {
            case .lock: Self.lock
            case .sleep: "pmset sleepnow >/dev/null && echo \(Reply.done.line)"
            case .restart: "shutdown -r now >/dev/null && echo \(Reply.done.line)"
            case .shutDown: "shutdown -h now >/dev/null && echo \(Reply.done.line)"
            }
        return UnixScripts.command(body, as: privilege)
    }

    /// macOS has no command that locks the screen. Turning the display off locks it only if the Mac is set to
    /// ask for a password right away, so that is checked first.
    private static let lock = """
        setting=$(sysadminctl -screenLock status 2>&1)
        case "$setting" in
        *"delay is immediate"*) pmset displaysleepnow && echo \(Reply.done.line) ;;
        *"screenLock"*) echo \(Reply.noPassword.line) ;;
        *) echo \(Reply.unsupported.line) ;;
        esac
        """

    let diskLockCommand: RemoteCommand? = RemoteCommand(
        script: UnixScripts.prelude + """
            echo "filevault $(fdesetup isactive 2>/dev/null)"
            echo "version $(sw_vers -productVersion)"
            """
    )

    // MARK: Wake

    func wakeCommand(for address: MACAddress) -> RemoteCommand {
        UnixScripts.wake(
            address,
            broadcastAddresses: #"ifconfig | sed -n 's/.*broadcast \([0-9.]*\).*/\1/p'"#
        )
    }
}

extension Substring {
    func value(after prefix: String) -> Substring? {
        hasPrefix(prefix) ? dropFirst(prefix.count) : nil
    }
}
