import Foundation
import PluggedInCore
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct CommandTests {
    @Test func passesInputAndReturnsEverything() async throws {
        let phone = try await PairedPhone(
            .init(exec: { command, input in
                ExecReply(output: Data(command.utf8) + input, error: Data("warning".utf8), status: 7)
            })
        )
        defer { phone.server.stop() }
        let session = try await phone.connect()
        var command = RemoteCommand.program("cat", "it's")
        command.standardInput = Secret("password\n")
        let result = try await session.run(command)
        #expect(result.outputText == #"'cat' 'it'\''s'password"# + "\n")
        #expect(result.errorText == "warning")
        #expect(result.exitStatus == 7)
    }

    @Test func movesLargeInputAndOutput() async throws {
        let phone = try await PairedPhone(
            .init(exec: { _, input in ExecReply(output: input, error: input) })
        )
        defer { phone.server.stop() }
        let session = try await phone.connect()
        let data = randomData(10 * 1024 * 1024)
        let result = try await session.run(
            RemoteCommand(
                .program("cat", arguments: []),
                standardInput: Secret(data),
                maximumOutputBytes: .max
            )
        )
        // Kept out of the macro, which takes minutes to compare large data that differs.
        let isSame = result.standardOutput == data && result.standardError == data
        #expect(isSame)
    }

    @Test func reportsASignalAsNoStatus() async throws {
        let phone = try await PairedPhone(.init(exec: { _, _ in ExecReply(signal: "KILL") }))
        defer { phone.server.stop() }
        #expect(try await phone.connect().run(.program("sleep")).exitStatus == nil)
    }

    @Test func stopsACommandThatPrintsTooMuch() async throws {
        let phone = try await PairedPhone(.init(exec: { _, _ in ExecReply(output: Data(count: 2000)) }))
        defer { phone.server.stop() }
        let session = try await phone.connect()
        await #expect(throws: HostConnectionError.outputTooLarge) {
            try await session.run(RemoteCommand(.program("yes", arguments: []), maximumOutputBytes: 1999))
        }
        #expect(try await session.run(RemoteCommand(.script("yes"), maximumOutputBytes: 2000)).isSuccess)
    }

    @Test func endsACommandThatTakesTooLong() async throws {
        let phone = try await PairedPhone(.init(exec: { _, _ in ExecReply(hangs: true) }))
        defer { phone.server.stop() }
        let session = try await phone.connect()
        await #expect(throws: HostConnectionError.timedOut) {
            try await session.run(
                RemoteCommand(.program("sleep", arguments: []), timeout: .milliseconds(200))
            )
        }
        #expect(await eventually { phone.server.events == ["signal TERM", "closed"] })
    }

    @Test func endsACommandWhenItsTaskIsCancelled() async throws {
        let phone = try await PairedPhone(.init(exec: { _, _ in ExecReply(hangs: true) }))
        defer { phone.server.stop() }
        let session = try await phone.connect()
        let task = Task { try await session.run(.program("sleep")) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await eventually { phone.server.events == ["signal TERM", "closed"] })
    }

    @Test func failsWhenTheConnectionIsLost() async throws {
        let phone = try await PairedPhone(.init(exec: { _, _ in ExecReply(hangs: true) }))
        defer { phone.server.stop() }
        let session = try await phone.connect()
        let task = Task { try await session.run(.program("sleep")) }
        try await Task.sleep(for: .milliseconds(200))
        phone.server.dropConnections()
        await #expect(throws: HostConnectionError.closed) { try await task.value }
    }

    @Test func reportsRefusals() async throws {
        let phone = try await PairedPhone(.init(refusesRequests: true))
        defer { phone.server.stop() }
        let session = try await phone.connect()
        await #expect(throws: HostConnectionError.channelRefused) { try await session.run(.program("ls")) }
        await #expect(throws: HostConnectionError.channelRefused) { try await session.openFiles() }
        await #expect(throws: HostConnectionError.channelRefused) {
            try await session.openShell(size: TerminalSize(columns: 80, rows: 24))
        }
        phone.server.update { $0.refusesSessions = true }
        await #expect(throws: HostConnectionError.channelRefused) { try await session.run(.program("ls")) }
    }

    @Test func runsManyCommandsAtOnce() async throws {
        let phone = try await PairedPhone(
            .init(exec: { command, _ in ExecReply(output: Data(command.utf8)) })
        )
        defer { phone.server.stop() }
        let session = try await phone.connect()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<200 {
                group.addTask {
                    let result = try await session.run(.program("echo", "\(number)"))
                    #expect(result.outputText == "'echo' '\(number)'")
                }
            }
            try await group.waitForAll()
        }
    }
}
