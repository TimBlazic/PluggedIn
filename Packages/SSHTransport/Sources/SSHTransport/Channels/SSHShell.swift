import Foundation
import NIOCore
import NIOSSH
import PluggedInCore
import Synchronization

struct SSHShell: ShellChannel {
    let output: AsyncThrowingStream<Data, any Error>

    private let channel: any Channel
    private let received: ShellOutput

    static func open(
        over connection: SSHConnection,
        platform: HostPlatform,
        size: TerminalSize
    ) async throws -> SSHShell {
        let received = ShellOutput()
        let started = Deferred<Void>()
        let channel = try await connection.openChannel(autoRead: false) {
            [ShellHandler(output: received, started: started)]
        }
        if platform == .macOS {
            // A Mac otherwise starts the shell without UTF-8. Linux sets its own language.
            channel.request(
                SSHChannelRequestEvent.EnvironmentRequest(
                    wantReply: false,
                    name: "LANG",
                    value: "en_US.UTF-8"
                )
            )
        }
        channel.request(
            SSHChannelRequestEvent.PseudoTerminalRequest(
                wantReply: true,
                term: "xterm-256color",
                terminalCharacterWidth: size.columns,
                terminalRowHeight: size.rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0,
                terminalModes: SSHTerminalModes([:])
            )
        )
        channel.request(SSHChannelRequestEvent.ShellRequest(wantReply: true))
        do {
            try await started.value(within: connection.timing.channelLimit, on: channel.eventLoop)
        } catch {
            channel.close(promise: nil)
            throw error
        }
        return SSHShell(channel: channel, received: received)
    }

    private init(channel: any Channel, received: ShellOutput) {
        self.channel = channel
        self.received = received
        output = AsyncThrowingStream { try await received.next(from: channel) }
    }

    func send(_ input: Data) async throws {
        try await channel.send(ByteBuffer(bytes: input))
    }

    func resize(to size: TerminalSize) async throws {
        guard channel.isActive else { throw HostConnectionError.closed }
        channel.request(
            SSHChannelRequestEvent.WindowChangeRequest(
                terminalCharacterWidth: size.columns,
                terminalRowHeight: size.rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0
            )
        )
    }

    func close() async {
        received.finish(.success(()))
        channel.close(promise: nil)
    }
}

/// Holds output until the terminal asks for it. The channel is read only while this is empty, so a command
/// that prints without end is slowed down instead of filling the phone's memory.
final class ShellOutput: Sendable {
    private struct State {
        var buffer = ByteBuffer()
        var end: Result<Void, any Error>?
        var waiter: Deferred<Void>?
    }

    private enum Step {
        case chunk(Data)
        case end(Result<Void, any Error>)
        case wait(Deferred<Void>)
    }

    private static let chunkSize = 64 * 1024

    private let state = Mutex(State())

    func append(_ bytes: ByteBuffer) {
        state.withLock { state in
            guard state.end == nil else { return }
            state.buffer.writeImmutableBuffer(bytes)
            state.buffer.discardReadBytes()
        }
        wake()
    }

    func finish(_ result: Result<Void, any Error>) {
        state.withLock { state in
            if state.end == nil { state.end = result }
        }
        wake()
    }

    func next(from channel: any Channel) async throws -> Data? {
        while true {
            switch nextStep() {
            case .chunk(let data): return data
            case .end(let result):
                try result.get()
                return nil
            case .wait(let waiter):
                channel.read()
                try await waiter.value()
            }
        }
    }

    private func nextStep() -> Step {
        state.withLock { state in
            let count = min(state.buffer.readableBytes, Self.chunkSize)
            if count > 0, let bytes = state.buffer.readBytes(length: count) {
                return .chunk(Data(bytes))
            }
            if let end = state.end { return .end(end) }
            let waiter = Deferred<Void>()
            state.waiter = waiter
            return .wait(waiter)
        }
    }

    private func wake() {
        let waiter = state.withLock { state in
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resolve(.success(()))
    }
}

private final class ShellHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let output: ShellOutput
    private let started: Deferred<Void>
    /// The terminal and the shell are confirmed one after the other.
    private var pendingConfirmations = 2

    init(output: ShellOutput, started: Deferred<Void>) {
        self.output = output
        self.started = started
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard case .byteBuffer(let bytes) = unwrapInboundIn(data).data else { return }
        output.append(bytes)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent:
            pendingConfirmations -= 1
            if pendingConfirmations == 0 { started.resolve(.success(())) }
        case is ChannelFailureEvent:
            started.resolve(.failure(HostConnectionError.channelRefused))
        default:
            break
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        started.resolve(.failure(HostConnectionError.closed))
        output.finish(.failure(HostConnectionError.closed))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        started.resolve(.failure(HostConnectionError.closed))
        output.finish(.success(()))
    }
}
