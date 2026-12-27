import Foundation
import NIOCore
import NIOSSH
import PluggedInCore

struct SSHTunnel: Tunnel {
    private let channel: any Channel
    private let received: ChannelOutput

    static func open(over connection: SSHConnection, to port: NetworkPort) async throws -> SSHTunnel {
        let target = SSHChannelType.DirectTCPIP(
            targetHost: "127.0.0.1",
            targetPort: Int(port.rawValue),
            originatorAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 0)
        )
        let received = ChannelOutput()
        let channel = try await connection.openChannel(.directTCPIP(target), autoRead: false) {
            [TunnelHandler(output: received)]
        }
        return SSHTunnel(channel: channel, received: received)
    }

    func receive() async throws -> Data? {
        try await received.next(from: channel)
    }

    func send(_ data: Data) async throws {
        try await channel.send(ByteBuffer(bytes: data))
    }

    func close() async {
        received.finish(.success(()))
        channel.close(promise: nil)
    }
}

private final class TunnelHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let output: ChannelOutput

    init(output: ChannelOutput) {
        self.output = output
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard message.type == .channel, case .byteBuffer(let bytes) = message.data else { return }
        output.append(bytes)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if case ChannelEvent.inputClosed = event { output.finish(.success(())) }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        output.finish(.failure(HostConnectionError.closed))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        output.finish(.success(()))
        context.fireChannelInactive()
    }
}
