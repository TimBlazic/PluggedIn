import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import TerminalFeature

/// Answers each command the way a computer would, including the folder it ended in.
private final class ScriptComputer: HostConnecting, HostSession {
    private let scripts = Mutex<[String]>([])
    private let answer: @Sendable (_ mark: String) async throws -> CommandResult

    init(answer: @escaping @Sendable (_ mark: String) async throws -> CommandResult) {
        self.answer = answer
    }

    var received: [String] { scripts.withLock { $0 } }

    func connect(to host: Host) async throws -> any HostSession { self }

    func run(_ command: RemoteCommand) async throws -> CommandResult {
        guard case .script(let launcher) = command.body, !launcher.contains("folder-"),
            let text = command.standardInput?.revealText(),
            let mark = text.firstMatch(of: #/folder-[0-9A-F-]+:/#)
        else { throw HostConnectionError.channelRefused }
        scripts.withLock { $0.append(text) }
        return try await answer(String(mark.output))
    }

    func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel {
        throw HostConnectionError.channelRefused
    }
}

@MainActor
struct CommandTranscriptTests {
    private func finish(_ transcript: CommandTranscript) async throws {
        for _ in 0..<500 where transcript.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!transcript.isRunning)
    }

    @Test func theNextCommandRunsWhereTheLastOneEnded() async throws {
        let computer = ScriptComputer {
            CommandResult(exitStatus: 0, standardOutput: Data("a.txt\n\n\($0)/Users/ana/It's here\n".utf8))
        }
        let transcript = CommandTranscript(host: .samples[0], connector: computer)
        transcript.run("  cd 'It'\\''s here' && ls ")
        try await finish(transcript)
        #expect(transcript.folder == "/Users/ana/It's here")
        #expect(transcript.entries[0].state == .finished(output: "a.txt", exitStatus: 0, isCut: false))

        transcript.run("pwd")
        try await finish(transcript)
        #expect(!computer.received[0].contains("cd -- "))
        #expect(computer.received[1].contains("cd -- "))
    }

    @Test func keepsTheFolderWhenTheComputerDoesNotSayIt() async throws {
        let computer = ScriptComputer { _ in CommandResult(exitStatus: 2, standardOutput: Data("no".utf8)) }
        let transcript = CommandTranscript(host: .samples[0], connector: computer)
        transcript.run("(")
        try await finish(transcript)
        #expect(transcript.folder == nil)
        #expect(transcript.entries[0].state == .finished(output: "no", exitStatus: 2, isCut: false))
    }

    @Test func runsOneCommandAtATimeAndStops() async throws {
        let computer = ScriptComputer { _ in
            try await Task.sleep(for: .seconds(60))
            return CommandResult(exitStatus: 0)
        }
        let transcript = CommandTranscript(host: .samples[0], connector: computer)
        transcript.run("   ")
        #expect(transcript.entries.isEmpty)
        transcript.run("sleep 60")
        transcript.run("ls")
        #expect(transcript.entries.map(\.command) == ["sleep 60"])
        transcript.stop()
        #expect(transcript.entries[0].state == .stopped)
        #expect(!transcript.isRunning)
    }

    @Test func explainsAFailedConnection() async throws {
        let connector = ScriptedConnector()
        connector.fail(with: [HostConnectionError.unreachable])
        let transcript = CommandTranscript(host: .samples[0], connector: connector)
        transcript.run("ls")
        try await finish(transcript)
        guard case .failed(let reason) = transcript.entries[0].state else {
            Issue.record("The command should have failed")
            return
        }
        #expect(reason.hasPrefix("Can't reach"))
    }

    @Test(arguments: [
        ("\u{1B}[1;31mred\u{1B}[0m", "red"),
        ("10%\r50%\r100%\ndone\n", "100%\ndone"),
        ("one\r\ntwo\r\n", "one\ntwo"),
        ("\u{1B}]0;title\u{07}text\u{08}", "text"),
        ("a\tb\n\nc", "a\tb\n\nc"),
    ])
    func showsPlainText(_ printed: String, _ expected: String) {
        #expect(PlainOutput.text(printed) == expected)
    }
}
