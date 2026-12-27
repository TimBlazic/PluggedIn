import Foundation
import PluggedInCore
import Testing

@testable import ManageFeature

@MainActor
struct CommandsTests {
    private let file = FileManager.default.temporaryDirectory.appending(
        path: "\(UUID().uuidString)/commands.json"
    )

    private func model(_ connector: ScriptedConnector) -> CommandsModel {
        CommandsModel(
            runner: HostRunner(host: .mac, connector: connector),
            store: SavedCommandStore(fileURL: file)
        )
    }

    @Test func keepsCommandsPerComputer() async throws {
        let store = SavedCommandStore(fileURL: file)
        var mine = SavedCommand(hostID: Host.mac.id, name: "A", script: "date")
        try await store.save(mine)
        try await store.save(SavedCommand(hostID: Host.linux.id, name: "B", script: "uptime"))
        mine.name = "C"
        try await store.save(mine)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try await SavedCommandStore(fileURL: file).commands(for: Host.mac.id) == [mine])
        try await store.removeCommands(for: Host.mac.id)
        #expect(try await store.commands(for: Host.mac.id).isEmpty)
        #expect(try await store.commands(for: Host.linux.id).count == 1)
    }

    @Test func leavesAFileOfAnOlderVersionOutOfBackups() async throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("{}".utf8).write(to: file)
        _ = SavedCommandStore(fileURL: file)
        let saved = URL(filePath: file.path)
        #expect(try saved.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func neverOverwritesADamagedFile() async throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("damaged".utf8).write(to: file)
        let model = model(ScriptedConnector())
        let saved = await model.save(SavedCommand(hostID: Host.mac.id, name: "A", script: "date"))
        #expect(!saved)
        #expect(model.notice != nil)
        #expect(try Data(contentsOf: file) == Data("damaged".utf8))
    }

    @Test func runsOnlyAfterConfirmation() async throws {
        let connector = ScriptedConnector([.success(output("\u{1B}[31mred\u{1B}[0m\r\n", exitStatus: 3))])
        let model = model(connector)
        let command = SavedCommand(hostID: Host.mac.id, name: "A", script: "echo $HOME")
        model.tap(command)
        #expect(model.pending == command)
        #expect(model.run == nil)

        model.start(command)
        while model.run?.state == .running { await Task.yield() }
        #expect(model.run?.state == .finished(output: "red\n", exitStatus: 3, isCut: false))
        #expect(connector.commands.map(\.body) == [.script(#"eval "$(cat)""#)])
        #expect(connector.commands.map(\.standardInput) == [Secret("echo $HOME")])
    }

    @Test func explainsATimeout() async {
        let model = model(ScriptedConnector([.failure(HostConnectionError.timedOut)]))
        model.start(SavedCommand(hostID: Host.mac.id, name: "A", script: "sleep 999"))
        while model.run?.state == .running { await Task.yield() }
        guard case .failed(let problem) = model.run?.state else {
            Issue.record("Expected a failure")
            return
        }
        #expect(problem.message.contains("may still be running"))
    }
}

struct DisplayTextTests {
    @Test func hidesNothing() {
        #expect(DisplayText.line("a\u{202E}b\nc") == "a\u{FFFD}b\u{FFFD}c")
        #expect(DisplayText.block("a\u{1B}]0;title\u{07}b\tc\rd\u{08}") == "ab\tc\nd")
    }
}
