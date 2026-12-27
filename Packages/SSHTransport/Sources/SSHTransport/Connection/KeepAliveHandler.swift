import NIOCore
import NIOSSH

/// Closes a connection whose other end has stopped answering, such as a computer that fell asleep.
///
/// It counts silent intervals instead of measuring time, because iOS can suspend the app for longer than any
/// time limit while the connection stays usable.
final class KeepAliveHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    private let interval: TimeAmount
    private let silentIntervalLimit = 3
    private var silentIntervals = 0
    private var timer: RepeatedTask?

    init(interval: TimeAmount) {
        self.interval = interval
    }

    /// Call only after login, because the library sends these requests only then.
    func start(context: ChannelHandlerContext) {
        let handler = NIOLoopBound(self, eventLoop: context.eventLoop)
        let channel = context.channel
        timer = context.eventLoop.scheduleRepeatedTask(initialDelay: interval, delay: interval) { _ in
            handler.value.check(channel)
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        silentIntervals = 0
        context.fireChannelRead(data)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        timer?.cancel()
    }

    private func check(_ channel: any Channel) {
        guard silentIntervals < silentIntervalLimit else {
            channel.close(promise: nil)
            return
        }
        silentIntervals += 1
        // The library can't send OpenSSH's own keepalive request. Every server has to answer this one too,
        // and it changes nothing because the app never asks for a forwarded port.
        let ssh = try? channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
        ssh?.sendTCPForwardingRequest(.cancel(host: "localhost", port: 0))
    }
}
