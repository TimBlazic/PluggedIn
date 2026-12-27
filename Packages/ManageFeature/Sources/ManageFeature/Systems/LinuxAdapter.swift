import Foundation
import PluggedInCore

/// Reads `/proc` directly. Its format is the same on every distribution, while `ps` and `top` differ.
struct LinuxAdapter: SystemAdapter {
    let canAskToQuit = true

    // MARK: Health

    let healthCommand = RemoteCommand(
        script: UnixScripts.prelude + """
            read -r before </proc/stat; sleep 1; read -r after </proc/stat
            echo "before $before"; echo "after $after"
            grep -E '^(MemTotal|MemAvailable):' /proc/meminfo
            read -r uptime rest </proc/uptime; echo "uptime $uptime"
            echo "disk $(df -kP / | tail -n 1)"
            for supply in /sys/class/power_supply/*; do
                { read -r type <"$supply/type"; } 2>/dev/null || continue
                [ "$type" = Battery ] || continue
                scope=; { read -r scope <"$supply/scope"; } 2>/dev/null
                [ "$scope" = Device ] && continue
                level=; { read -r level <"$supply/capacity"; } 2>/dev/null
                state=; { read -r state <"$supply/status"; } 2>/dev/null
                echo "battery $level $state"
                break
            done
            exit 0
            """
    )

    func health(from result: CommandResult) throws -> HealthReading {
        var reading = HealthReading()
        var before: CPUTicks?
        var after: CPUTicks?
        var total: Int64?
        var available: Int64?

        for line in result.lines {
            let words = line.split(separator: " ")
            guard let key = words.first else { continue }
            switch key {
            case "before": before = CPUTicks(words.dropFirst())
            case "after": after = CPUTicks(words.dropFirst())
            case "MemTotal:": total = words.dropFirst().first.flatMap { Int64($0) }
            case "MemAvailable:": available = words.dropFirst().first.flatMap { Int64($0) }
            case "uptime": reading.uptime = words.last.flatMap { Double($0) }.flatMap { Uptime(seconds: $0) }
            case "disk": reading.disk = UnixScripts.diskUsage(fromLine: line.dropFirst(5))
            case "battery":
                reading.battery = words.dropFirst().first.flatMap { Double($0) }
                    .flatMap { Battery(percent: $0, isPluggedIn: words.last != "Discharging") }
            default: break
            }
        }
        if let before, let after, after.total > before.total {
            reading.cpu = Fraction(1 - (after.idle - before.idle) / (after.total - before.total))
        }
        if let total, let available { reading.memory = Usage(total: total, free: available, unit: 1024) }
        return try reading.checked()
    }

    /// The first line of `/proc/stat`: the time all processors spent on each kind of work.
    private struct CPUTicks {
        var idle: Double
        var total: Double

        init?(_ words: ArraySlice<Substring>) {
            // The guest columns after the eighth are already part of the first two.
            let ticks = words.dropFirst().prefix(8).compactMap { Double($0) }
            guard words.first == "cpu", ticks.count >= 5 else { return nil }
            idle = ticks[3] + ticks[4]
            total = ticks.reduce(0, +)
        }
    }

    // MARK: Processes

    /// Takes two samples, because `/proc` only counts the processor time used since a process started.
    let processListCommand = RemoteCommand(
        script: UnixScripts.prelude + """
            sample() {
                read -r cpu </proc/stat; echo "sample $cpu"
                for folder in /proc/[0-9]*; do
                    { read -r line <"$folder/stat"; } 2>/dev/null && printf '%s\\n' "$line"
                done
            }
            [ -r /proc/stat ] || exit 1
            echo "page $(getconf PAGESIZE 2>/dev/null || echo 4096)"
            echo "processors $(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
            sample; sleep 1; sample
            exit 0
            """
    )

    func processes(from result: CommandResult) throws -> [RemoteProcess] {
        var pageSize: Int64 = 4096
        var processors = 1.0
        var totals: [Double] = []
        var samples: [[Stat]] = []
        for line in result.lines {
            if let value = line.value(after: "page ") {
                pageSize = Int64(value) ?? pageSize
            } else if let value = line.value(after: "processors ") {
                processors = max(1, Double(value) ?? 1)
            } else if let value = line.value(after: "sample ") {
                totals.append(CPUTicks(value.split(separator: " ")[...])?.total ?? 0)
                samples.append([])
            } else if let stat = Stat(line), !samples.isEmpty {
                samples[samples.count - 1].append(stat)
            }
        }
        guard samples.count == 2, !samples[1].isEmpty else { throw ManageError.unexpectedOutput }

        let earlier = Dictionary(samples[0].map { ($0.identity, $0.ticks) }, uniquingKeysWith: { $1 })
        let elapsed = (totals[1] - totals[0]) / processors
        return samples[1].filter { !$0.isKernelThread && $0.id > 1 }.map { stat in
            let used = earlier[stat.identity].map { stat.ticks - $0 }
            return RemoteProcess(
                id: stat.id,
                startMark: stat.start,
                name: stat.name,
                cpuPercent: used.flatMap { elapsed > 0 ? max(0, $0 / elapsed * 100) : nil },
                memory: stat.pages.scaled(by: pageSize)
            )
        }
    }

    /// One line of `/proc/<id>/stat`. The name is in parentheses and may contain anything, even `)`.
    private struct Stat {
        var id: Int
        var name: String
        var isKernelThread: Bool
        var ticks: Double
        var start: String
        var pages: Int64

        var identity: String { "\(id) \(start)" }

        init?(_ line: Substring) {
            guard let open = line.firstIndex(of: "("), let close = line.lastIndex(of: ")"), open < close,
                let id = Int(line[..<open].trimmingCharacters(in: .whitespaces))
            else { return nil }
            let fields = line[line.index(after: close)...].split(separator: " ")
            guard fields.count >= 22, let user = Double(fields[11]), let system = Double(fields[12]),
                UInt64(fields[19]) != nil, let pages = Int64(fields[21])
            else { return nil }
            self.id = id
            name = String(line[line.index(after: open)..<close])
            // Process 2 starts every thread of the kernel.
            isKernelThread = id == 2 || fields[1] == "2"
            ticks = user + system
            start = String(fields[19])
            self.pages = pages
        }
    }

    func endCommand(for process: RemoteProcess, force: Bool, as privilege: Privilege) -> RemoteCommand {
        UnixScripts.command(
            """
            set -f
            stat=; { read -r stat </proc/\(process.id)/stat; } 2>/dev/null
            set -- ${stat##*) }
            if [ $# -lt 20 ]; then echo \(Reply.gone.line); exit 0; fi
            shift 19
            if [ "$1" != \(ShellQuoting.posix(process.startMark)) ]; then echo \(Reply.changed.line)
            elif kill -\(UnixScripts.signal(force)) \(process.id) 2>/dev/null; then echo \(Reply.done.line)
            elif [ -d /proc/\(process.id) ]; then echo \(Reply.denied.line)
            else echo \(Reply.gone.line)
            fi
            """,
            as: privilege
        )
    }

    // MARK: Power

    func initialPrivilege(for action: PowerAction) -> Privilege {
        action == .lock ? .account : .administratorWithoutPassword
    }

    func powerCommand(for action: PowerAction, as privilege: Privilege) -> RemoteCommand {
        let body =
            switch action {
            case .lock: Self.lock
            case .sleep: Self.systemd("suspend", otherwise: "echo \(Reply.unsupported.line)")
            case .restart: Self.systemd("reboot", otherwise: "shutdown -r now && echo \(Reply.done.line)")
            case .shutDown: Self.systemd("poweroff", otherwise: "shutdown -h now && echo \(Reply.done.line)")
            }
        return UnixScripts.command(body, as: privilege)
    }

    private static func systemd(_ verb: String, otherwise: String) -> String {
        """
        if [ -d /run/systemd/system ]; then systemctl --no-ask-password \(verb) && echo \(Reply.done.line)
        else \(otherwise)
        fi
        """
    }

    /// Locks each desktop session of this account. Locking all sessions at once would need a password.
    private static let lock = """
        command -v loginctl >/dev/null 2>&1 || { echo \(Reply.unsupported.line); exit 0; }
        found=
        for session in $(loginctl --no-legend list-sessions | awk '{print $1}'); do
            details=$(loginctl show-session "$session" -p User -p Type)
            case "$details" in *"User=$(id -u)"*) ;; *) continue ;; esac
            case "$details" in *Type=x11*|*Type=wayland*) ;; *) continue ;; esac
            loginctl --no-ask-password lock-session "$session" || exit 1
            found="$found $session"
        done
        [ -n "$found" ] || { echo \(Reply.noSession.line); exit 0; }
        sleep 1
        for session in $found; do
            case "$(loginctl show-session "$session" -p LockedHint)" in
            LockedHint=yes) ;;
            *) echo \(Reply.requested.line); exit 0 ;;
            esac
        done
        echo \(Reply.done.line)
        """

    let diskLockCommand: RemoteCommand? = nil

    // MARK: Wake

    func wakeCommand(for address: MACAddress) -> RemoteCommand {
        UnixScripts.wake(
            address,
            broadcastAddresses: #"ip -o -4 addr show up 2>/dev/null | sed -n 's/.* brd \([0-9.]*\).*/\1/p'"#
        )
    }
}
