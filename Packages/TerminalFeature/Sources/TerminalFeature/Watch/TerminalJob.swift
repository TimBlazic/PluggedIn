import Foundation
import PluggedInCore

/// The program that runs in a kept terminal, seen from outside it.
struct TerminalJob: Equatable, Sendable {
    enum Ending: String, Sendable {
        case finished
        /// An AI agent stopped printing. It stays open after its work, so its end says nothing.
        case waiting
    }

    let program: String

    /// - Parameter commandLine: As the computer lists it. It may hold a password, so only the name is kept.
    init(commandLine: String) {
        let words = commandLine.split(whereSeparator: \.isWhitespace).map(Self.name)
        var name = words.first ?? ""
        if Self.interpreters.contains(name), words.count > 1, !words[1].hasPrefix("-") { name = words[1] }
        let readable = name.unicodeScalars.filter {
            $0.properties.generalCategory != .format && $0.value >= 0x20
        }
        name = String(String.UnicodeScalarView(readable).prefix(40))
        program = name.isEmpty ? "The command" : name
    }

    var isAgent: Bool { Self.agents.contains(program) }

    /// `nil` when the shell waits for a command.
    static func find(in kept: KeptTerminal, over session: any HostSession) async throws -> TerminalJob? {
        let lines = try await session.run(.script(looking(in: kept))).outputText.split(
            whereSeparator: \.isNewline
        )
        guard lines.first == "busy" else { return nil }
        return TerminalJob(commandLine: lines.dropFirst().first.map(String.init) ?? "")
    }

    func waitUntilDone(in kept: KeptTerminal, over session: any HostSession) async throws -> Ending {
        var command = RemoteCommand.script(waiting(in: kept))
        command.timeout = .seconds(24 * 60 * 60)
        let answer = try await session.run(command).outputText.split(whereSeparator: \.isNewline).last
        guard let answer, let ending = Ending(rawValue: String(answer)) else {
            throw HostConnectionError.closed
        }
        return ending
    }

    private static let interpreters: Set = [
        "node", "bun", "deno", "python", "python3", "ruby", "perl", "sh", "bash", "zsh",
    ]
    private static let agents: Set = [
        "aider", "amp", "claude", "codex", "copilot", "crush", "cursor-agent", "gemini", "goose", "opencode",
        "qwen",
    ]

    private static func name(_ word: Substring) -> String {
        let last = word.split(separator: "/").last.map(String.init) ?? ""
        for ending in [".js", ".mjs", ".py", ".rb", ".sh"] where last.hasSuffix(ending) {
            return String(last.dropLast(ending.count))
        }
        return last
    }

    /// Defines `job`, the process group the terminal listens to. It is the shell's own while nothing runs.
    private static func start(in kept: KeptTerminal) -> String {
        KeptTerminal.preparation + kept.shellFinder + """
            field() { ps -o "$1=" -p "$2" | tr -d ' '; }
            job() { field tpgid "$shell"; }
            own=$(field pgid "${shell:-0}")

            """
    }

    private static func looking(in kept: KeptTerminal) -> String {
        start(in: kept) + """
            [ -n "$own" ] || exit
            now=$(job)
            [ "$now" = "$own" ] && exit
            echo busy
            ps -o args= -p "$now"
            """
    }

    /// The shell takes over for a moment between the parts of `a && b`, so it has to be idle twice in a row.
    /// An agent that has been quiet for a while waits for its owner, who gets some time to answer it first.
    /// The script ends by itself when the phone is gone.
    private func waiting(in kept: KeptTerminal) -> String {
        let checkingSilence = """
            time=$(date +%s)
            silence=$((time - $(stat -c %Y "$tty" 2>/dev/null || stat -f %m "$tty")))
            if [ "$silence" -ge 25 ] && [ $((time - began)) -ge 20 ]; then echo waiting; exit; fi
            """
        return Self.start(in: kept) + """
            tty=/dev/$(field tty "${shell:-0}")
            began=$(date +%s)
            idle=0
            while [ "$idle" -lt 2 ]; do
                sleep 2
                [ "$(field ppid $$)" = "$PPID" ] || exit
                now=$(job)
                if [ -z "$now" ] || [ "$now" = "$own" ]; then
                    idle=$((idle + 1))
                    continue
                fi
                idle=0
                \(isAgent ? checkingSilence : "")
            done
            echo finished
            """
    }
}
