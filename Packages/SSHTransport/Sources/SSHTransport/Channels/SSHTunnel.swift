import NIOCore
import NIOSSH
import NIOTransportServices
import PluggedInCore

struct SSHTunnel: Tunnel {
    let localPort: NetworkPort

    private let listener: any Channel
    private let remote: any Channel

    static func open(over connection: SSHConnection, to port: NetworkPort) async throws -> SSHTunnel {
        let target = SSHChannelType.DirectTCPIP(
            targetHost: "127.0.0.1",
            targetPort: Int(port.rawValue),
            originatorAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 0)
        )
        // Connecting to the computer's port first means a refusal is reported here.
        let remote = try await connection.openChannel(.directTCPIP(target), autoRead: false) {
            [TunnelDataCodec(), TunnelEnd()]
        }

        let listener: any Channel
        do {
            // Both ends share one event loop, so they can call each other directly.
            listener = try await NIOTSListenerBootstrap(group: connection.eventLoop)
                .serverChannelInitializer { server in
                    server.eventLoop.makeCompletedFuture {
                        try server.pipeline.syncOperations.addHandler(StopListeningHandler())
                    }
                }
                .childChannelOption(.autoRead, value: false)
                .childChannelOption(.allowRemoteHalfClosure, value: true)
                .childChannelInitializer { local in
                    local.eventLoop.makeCompletedFuture {
                        let remoteEnd = try remote.pipeline.syncOperations.handler(type: TunnelEnd.self)
                        try local.pipeline.syncOperations.addHandler(TunnelEnd(joining: remoteEnd))
                    }
                }
                .bind(host: "127.0.0.1", port: 0)
                .get()
        } catch {
            remote.close(promise: nil)
            throw HostConnectionError.closed
        }
        remote.closeFuture.whenComplete { _ in listener.close(promise: nil) }

        guard let port = listener.localAddress?.port.flatMap(NetworkPort.init), !Task.isCancelled else {
            remote.close(promise: nil)
            throw CancellationError()
        }
        return SSHTunnel(localPort: port, listener: listener, remote: remote)
    }

    func close() async {
        remote.eventLoop.execute {
            let end = try? remote.pipeline.syncOperations.handler(type: TunnelEnd.self)
            end?.disconnectPartner()
            remote.close(promise: nil)
        }
        listener.close(promise: nil)
        try? await listener.closeFuture.get()
    }
}

/// Stops listening after the first connection.
private final class StopListeningHandler: ChannelInboundHandler {
    typealias InboundIn = any Channel

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(data)
        context.close(promise: nil)
    }
}

/// One end of a tunnel. It reads only while the other end can take more, so neither side piles up data.
private final class TunnelEnd: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer

    struct AlreadyInUse: Error {}

    private var context: ChannelHandlerContext?
    private var partner: TunnelEnd?
    private var wasJoined = false
    private var hasReadEverything = false
    private var finishedWriting: EventLoopFuture<Void>?

    init() {}

    init(joining other: TunnelEnd) throws {
        guard !other.wasJoined else { throw AlreadyInUse() }
        other.wasJoined = true
        other.partner = self
        wasJoined = true
        partner = other
    }

    /// Closes the other end at once, without waiting for data on its way there.
    func disconnectPartner() {
        guard let other = partner else { return }
        partner = nil
        other.partner = nil
        other.context?.close(promise: nil)
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        partner = nil
    }

    func channelActive(context: ChannelHandlerContext) {
        readWhilePartnerKeepsUp()
        partner?.readWhilePartnerKeepsUp()
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        partner?.context?.write(data, promise: nil)
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        partner?.context?.flush()
        // The last data and the end can arrive together, and the end is only reported after this call.
        context.eventLoop.assumeIsolated().execute { self.readWhilePartnerKeepsUp() }
    }

    func channelWritabilityChanged(context: ChannelHandlerContext) {
        partner?.readWhilePartnerKeepsUp()
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if case ChannelEvent.inputClosed = event {
            hasReadEverything = true
            partner?.finishWriting()
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        partner?.finishWriting(thenClose: true)
        context.fireChannelInactive()
    }

    /// Never reads past the end: Network.framework answers that with an error and closes the connection, which
    /// loses the replies still on their way.
    private func readWhilePartnerKeepsUp() {
        guard !hasReadEverything, let partner = partner?.context?.channel, partner.isWritable else { return }
        context?.read()
    }

    private func finishWriting(thenClose: Bool = false) {
        guard let context else { return }
        let finished: EventLoopFuture<Void>
        if let finishedWriting {
            finished = finishedWriting
        } else {
            finished = context.close(mode: .output)
            finishedWriting = finished
        }
        if thenClose {
            // Closing sooner would drop data that is still waiting to be sent.
            finished.whenComplete { [channel = context.channel] _ in channel.close(promise: nil) }
        }
    }
}

/// Lets a tunnel treat an SSH channel like a plain connection.
final class TunnelDataCodec: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard message.type == .channel, case .byteBuffer(let bytes) = message.data else { return }
        context.fireChannelRead(wrapInboundOut(bytes))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let message = SSHChannelData(type: .channel, data: .byteBuffer(unwrapOutboundIn(data)))
        context.write(wrapOutboundOut(message), promise: promise)
    }
}
