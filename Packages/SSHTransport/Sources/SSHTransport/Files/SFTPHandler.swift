import NIOCore
import NIOSSH
import PluggedInCore

/// Sends requests to the computer's SFTP server and matches the replies, which can arrive in any order.
final class SFTPHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData

    private struct InvalidMessage: Error {}

    private struct Pending {
        let reply: Deferred<SFTPResponse>
        /// The file this request creates.
        let newFile: String?
    }

    private let started: Deferred<Void>
    private var isStarted = false
    private var hasEnded = false
    private var context: ChannelHandlerContext?
    private var received = ByteBuffer()
    private var nextID: UInt32 = 0
    private var pending: [UInt32: Pending] = [:]

    init(started: Deferred<Void>) {
        self.started = started
    }

    func send(_ request: SFTPRequest, reply: Deferred<SFTPResponse>) {
        guard let context, isStarted, !hasEnded else {
            reply.resolve(.failure(HostConnectionError.closed))
            return
        }
        let id = nextID
        nextID &+= 1
        if case .open(let path, .createNew, _) = request {
            pending[id] = Pending(reply: reply, newFile: path)
        } else {
            pending[id] = Pending(reply: reply, newFile: nil)
        }
        write(request.encoded(id: id), context: context)
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        end()
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent: write(SFTPRequest.initialization(), context: context)
        case is ChannelFailureEvent: started.resolve(.failure(HostConnectionError.channelRefused))
        default: break
        }
        context.fireUserInboundEventTriggered(event)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard !hasEnded, message.type == .channel, case .byteBuffer(let bytes) = message.data else { return }
        if received.readableBytes == 0 {
            received = bytes
        } else {
            received.writeImmutableBuffer(bytes)
        }
        do {
            while let packet = try nextPacket() {
                try handle(packet)
            }
            received.discardReadBytes()
        } catch {
            errorCaught(context: context, error: error)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        end()
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        end()
    }

    private func nextPacket() throws -> ByteBuffer? {
        guard let length = received.getInteger(at: received.readerIndex, as: UInt32.self) else { return nil }
        guard (1...SFTPResponse.maximumLength).contains(Int(length)) else { throw InvalidMessage() }
        return received.readLengthPrefixedSlice(as: UInt32.self)
    }

    private func handle(_ packet: ByteBuffer) throws {
        var packet = packet
        guard let type = packet.readInteger(as: UInt8.self),
            let number = packet.readInteger(as: UInt32.self)
        else { throw InvalidMessage() }

        guard isStarted else {
            // The first message holds the version where others have an identifier.
            guard type == 2, number == SFTPResponse.version else { throw InvalidMessage() }
            isStarted = true
            started.resolve(.success(()))
            return
        }
        guard let response = SFTPResponse(type: type, body: &packet),
            let request = pending.removeValue(forKey: number)
        else { throw InvalidMessage() }

        if !request.reply.resolve(.success(response)), case .handle(let handle) = response {
            // The task that opened this was cancelled, so nobody else would clean up.
            send(.close(handle), reply: Deferred())
            if let path = request.newFile { send(.removeFile(path), reply: Deferred()) }
        }
    }

    private func write(_ packet: ByteBuffer, context: ChannelHandlerContext) {
        let data = SSHChannelData(type: .channel, data: .byteBuffer(packet))
        context.writeAndFlush(wrapOutboundOut(data), promise: nil)
    }

    private func end() {
        hasEnded = true
        started.resolve(.failure(HostConnectionError.closed))
        let waiting = pending.values
        pending = [:]
        for request in waiting { request.reply.resolve(.failure(HostConnectionError.closed)) }
    }
}
