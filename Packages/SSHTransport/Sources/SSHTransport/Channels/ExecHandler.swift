import Foundation
import NIOCore
import NIOFoundationCompat
import NIOSSH
import PluggedInCore

/// Feeds one command its input and collects what it prints.
final class ExecHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData

    static func request(for commandLine: String) -> SSHChannelRequestEvent.ExecRequest {
        SSHChannelRequestEvent.ExecRequest(command: commandLine, wantReply: true)
    }

    /// Without this, a command that prints nothing would keep running after its channel closes.
    static let terminate = SSHChannelRequestEvent.SignalRequest(signal: "TERM")

    private let input: Secret?
    private let outputLimit: Int
    private let result: Deferred<CommandResult>

    private var hasStarted = false
    private var hasEnded = false
    private var hasExitStatus = false
    private var exitStatus: Int?
    private var standardOutput = Data()
    private var standardError = Data()

    init(input: Secret?, outputLimit: Int, result: Deferred<CommandResult>) {
        self.input = input
        self.outputLimit = outputLimit
        self.result = result
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = message.data else { return }
        guard standardOutput.count + standardError.count + bytes.readableBytes <= outputLimit else {
            result.resolve(.failure(HostConnectionError.outputTooLarge))
            return
        }
        switch message.type {
        case .channel: standardOutput.append(contentsOf: bytes.readableBytesView)
        case .stdErr: standardError.append(contentsOf: bytes.readableBytesView)
        default: break
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent:
            hasStarted = true
            if let input, !input.isEmpty {
                let bytes = context.channel.allocator.buffer(data: input.reveal())
                context.write(
                    wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(bytes))),
                    promise: nil
                )
            }
            context.close(mode: .output, promise: nil)
        case is ChannelFailureEvent:
            result.resolve(.failure(HostConnectionError.channelRefused))
        case let event as SSHChannelRequestEvent.ExitStatus:
            hasExitStatus = true
            exitStatus = event.exitStatus
        case is SSHChannelRequestEvent.ExitSignal:
            hasExitStatus = true
        case ChannelEvent.inputClosed:
            hasEnded = true
        default:
            break
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // A restart can cut the connection right after the command has finished.
        if !(hasExitStatus && hasEnded) {
            result.resolve(.failure(HostConnectionError.closed))
        }
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        guard hasStarted else {
            result.resolve(.failure(HostConnectionError.closed))
            return
        }
        result.resolve(
            .success(
                CommandResult(
                    exitStatus: exitStatus,
                    standardOutput: standardOutput,
                    standardError: standardError
                )
            )
        )
    }
}
