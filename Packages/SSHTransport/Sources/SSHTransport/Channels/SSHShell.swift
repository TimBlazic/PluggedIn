import Foundation
import NIOCore
import NIOSSH
import PluggedInCore

struct SSHShell: ShellChannel {
    let output: AsyncThrowingStream<Data, any Error>

    private let channel: any Channel
    private let received: ChannelOutput

    static func open(
        over connection: SSHConnection,
        platform: HostPlatform,
        size: TerminalSize,
        running commandLine: String?
    ) async throws -> SSHShell {
        let received = ChannelOutput()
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
        if let commandLine {
            channel.request(ExecHandler.request(for: commandLine))
        } else {
            channel.request(SSHChannelRequestEvent.ShellRequest(wantReply: true))
        }
        do {
            try await started.value(within: connection.timing.channelLimit, on: channel.eventLoop)
        } catch {
            channel.close(promise: nil)
            throw error
        }
        return SSHShell(channel: channel, received: received)
    }

    private init(channel: any Channel, received: ChannelOutput) {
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

private final class ShellHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let output: ChannelOutput
    private let started: Deferred<Void>
    /// The terminal and the shell are confirmed one after the other.
    private var pendingConfirmations = 2

    init(output: ChannelOutput, started: Deferred<Void>) {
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
