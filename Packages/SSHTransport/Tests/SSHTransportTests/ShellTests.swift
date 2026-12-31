import Foundation
import PluggedInCore
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct ShellTests {
    private let size = TerminalSize(columns: 80, rows: 24)

    @Test func echoesResizesAndEnds() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let shell = try await phone.connect().openShell(size: size)
        var output = shell.output.makeAsyncIterator()
        try await shell.send(Data("ls".utf8))
        #expect(try await output.next() == Data("ls".utf8))
        try await shell.resize(to: TerminalSize(columns: 100, rows: 40))
        #expect(await eventually { phone.server.events == ["pty xterm-256color 80x24", "resize 100x40"] })
        try await shell.send(Data("exit".utf8))
        #expect(try await output.next() == nil)
    }

    @Test func runsACommandInTheTerminal() async throws {
        let phone = try await PairedPhone(
            TestSSHServer.Behavior(exec: { command, _ in ExecReply(output: Data(command.utf8)) })
        )
        defer { phone.server.stop() }
        let shell = try await phone.connect().openShell(size: size, running: .program("top"))
        var output = Data()
        for try await chunk in shell.output { output += chunk }
        #expect(String(decoding: output, as: UTF8.self) == "'top'")
        #expect(phone.server.events.contains("pty xterm-256color 80x24"))
    }

    @Test func deliversEverythingInOrder() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let shell = try await phone.connect().openShell(size: size)
        try await shell.send(Data("flood".utf8))
        var count = 0
        for try await chunk in shell.output {
            #expect(chunk.count <= 64 * 1024)
            count += chunk.count
            if count == 16 * 1024 * 1024 { break }
        }
        #expect(count == 16 * 1024 * 1024)
    }

    /// Nobody reads the output here, so the flood has to stop at the size of the window.
    @Test func anUnreadShellHoldsBackTheComputer() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let session = try await phone.connect()
        let shell = try await session.openShell(size: size)
        try await shell.send(Data("flood".utf8))
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await session.run(.program("true")).isSuccess, "Other channels must keep working")
        await shell.close()
        var received = 0
        for try await chunk in shell.output { received += chunk.count }
        #expect(received == 0)
        #expect(await eventually { phone.server.events.contains("flood ended") })
    }

    @Test func aLostConnectionThrows() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let shell = try await phone.connect().openShell(size: size)
        var output = shell.output.makeAsyncIterator()
        phone.server.dropConnections()
        await #expect(throws: HostConnectionError.closed) { try await output.next() }
        await #expect(throws: HostConnectionError.closed) { try await shell.send(Data("x".utf8)) }
        await #expect(throws: HostConnectionError.closed) { try await shell.resize(to: size) }
    }

    @Test func closingEndsTheOutput() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let shell = try await phone.connect().openShell(size: size)
        let reader = Task {
            for try await _ in shell.output {}
        }
        try await Task.sleep(for: .milliseconds(50))
        await shell.close()
        try await reader.value
        #expect(await eventually { phone.server.events.contains("closed") })
    }
}
