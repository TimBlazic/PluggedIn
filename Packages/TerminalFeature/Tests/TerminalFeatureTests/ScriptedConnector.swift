import Foundation
import PluggedInCore
import Synchronization

@testable import TerminalFeature

/// Gives out shells that do only what a test tells them to.
final class ScriptedConnector: HostConnecting {
    private struct State {
        var failures: [any Error] = []
        var attempts = 0
        var sessions: [ScriptedSession] = []
        var answer: ScriptedSession.Answer?
    }

    private let state = Mutex(State())

    var attempts: Int { state.withLock { $0.attempts } }
    var sessions: [ScriptedSession] { state.withLock { $0.sessions } }
    var shells: [ScriptedShell] { sessions.flatMap(\.shells) }

    /// The next attempts fail with these errors, in order.
    func fail(with errors: [any Error]) {
        state.withLock { $0.failures += errors }
    }

    /// What computers print for the app's own scripts. Without it they refuse them.
    func answer(_ answer: @escaping ScriptedSession.Answer) {
        state.withLock { $0.answer = answer }
    }

    func connect(to host: Host) async throws -> any HostSession {
        try state.withLock { state in
            state.attempts += 1
            if !state.failures.isEmpty { throw state.failures.removeFirst() }
            let session = ScriptedSession(answer: state.answer)
            state.sessions.append(session)
            return session
        }
    }
}

final class ScriptedSession: HostSession {
    typealias Answer = @Sendable (_ script: String) async throws -> String

    private let answer: Answer?

    init(answer: Answer?) { self.answer = answer }

    func run(_ command: RemoteCommand) async throws -> CommandResult {
        guard let answer, case .script(let script) = command.body else {
            throw HostConnectionError.channelRefused
        }
        return CommandResult(exitStatus: 0, standardOutput: Data(try await answer(script).utf8))
    }

    private struct State {
        var shells: [ScriptedShell] = []
        var isClosed = false
    }

    private let state = Mutex(State())

    var shells: [ScriptedShell] { state.withLock { $0.shells } }
    var isClosed: Bool { state.withLock { $0.isClosed } }

    func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel {
        let shell = ScriptedShell(size: size, command: command)
        state.withLock { $0.shells.append(shell) }
        return shell
    }

    func close() async { state.withLock { $0.isClosed = true } }
}

final class ScriptedShell: ShellChannel {
    private struct State {
        var input = Data()
        var sizes: [TerminalSize]
        var isClosed = false
        var sendError: (any Error)?
    }

    let output: AsyncThrowingStream<Data, any Error>
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    private let state: Mutex<State>

    let command: RemoteCommand?

    init(size: TerminalSize, command: RemoteCommand? = nil) {
        self.command = command
        state = Mutex(State(sizes: [size]))
        (output, continuation) = AsyncThrowingStream.makeStream()
    }

    var input: String { state.withLock { String(decoding: $0.input, as: UTF8.self) } }
    var sizes: [TerminalSize] { state.withLock { $0.sizes } }
    var isClosed: Bool { state.withLock { $0.isClosed } }

    func print(_ text: String) { continuation.yield(Data(text.utf8)) }
    func exit() { continuation.finish() }
    func loseConnection() { continuation.finish(throwing: HostConnectionError.closed) }
    func failSending() { state.withLock { $0.sendError = HostConnectionError.closed } }

    func send(_ data: Data) async throws {
        try state.withLock { state in
            if let error = state.sendError { throw error }
            state.input += data
        }
    }

    func resize(to size: TerminalSize) async throws {
        state.withLock { $0.sizes.append(size) }
    }

    func close() async {
        state.withLock { $0.isClosed = true }
        continuation.finish()
    }
}

@MainActor
final class FakeSurface: TerminalSurface {
    var inputState = TerminalInputState()
    private(set) var shown = ""
    private(set) var sent: [UInt8] = []
    private(set) var typed = ""

    var sentText: String { String(decoding: sent, as: UTF8.self) }

    func show(_ output: ArraySlice<UInt8>) { shown += String(decoding: output, as: UTF8.self) }
    func send(_ bytes: [UInt8]) { sent += bytes }
    func insertText(_ text: String) { typed += text }
    func hideKeyboard() {}
}

/// What a terminal has no use for.
extension HostSession {
    func run(_ command: RemoteCommand) async throws -> CommandResult {
        throw HostConnectionError.channelRefused
    }
    func openTunnel(to port: NetworkPort) async throws -> any Tunnel {
        throw HostConnectionError.channelRefused
    }
    func openFiles() async throws -> any RemoteFileSystem { throw HostConnectionError.channelRefused }
    func waitUntilClosed() async {}
    func close() async {}
}

extension HostKeyFingerprint {
    static let sample = HostKey(wireFormat: Data("sample".utf8)).fingerprint
}
