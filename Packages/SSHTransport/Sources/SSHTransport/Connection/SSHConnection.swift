import NIOCore
import NIOSSH
import NIOTransportServices
import PluggedInCore
import Synchronization

/// A connection that has checked the computer's key and logged in.
struct SSHConnection: Sendable {
    struct Timing: Sendable {
        var connectLimit = Duration.seconds(15)
        var channelLimit = Duration.seconds(15)
        var keepAliveInterval = Duration.seconds(10)
    }

    /// Also bounds what one channel can buffer: the library accepts 64 packets, or 2 MiB, before it is read.
    private static let maximumPacketSize = 32 * 1024

    let channel: any Channel
    let timing: Timing

    var eventLoop: any EventLoop { channel.eventLoop }

    static func open(
        to host: Host,
        login: Login,
        timing: Timing,
        checkHostKey: @escaping HostKeyCheck
    ) async throws -> SSHConnection {
        let outcome = Deferred<Void>()
        let created = Mutex<(any Channel)?>(nil)

        // Each connection has its own event loop, because signing with the device key blocks it while Face ID
        // is on screen. A loop is only a dispatch queue, so there is nothing to shut down.
        let connecting = NIOTSConnectionBootstrap(group: NIOTSEventLoopGroup(defaultQoS: .userInitiated))
            .connectTimeout(TimeAmount(timing.connectLimit))
            .channelOption(NIOTSChannelOptions.waitForActivity, value: false)
            .channelOption(NIOTSChannelOptions.maximumReceiveLength, value: 64 * 1024)
            .channelInitializer { channel in
                created.withLock { $0 = channel }
                return channel.eventLoop.makeCompletedFuture {
                    let loginHandler = LoginHandler(
                        username: host.username,
                        login: login,
                        checkHostKey: checkHostKey,
                        outcome: outcome,
                        eventLoop: channel.eventLoop
                    )
                    try channel.pipeline.syncOperations.addHandlers([
                        KeepAliveHandler(interval: TimeAmount(timing.keepAliveInterval)),
                        sshHandler(for: channel, loginHandler: loginHandler),
                        loginHandler,
                    ])
                }
            }
            .connect(host: host.address.rawValue, port: Int(host.port.rawValue))

        connecting.whenFailure { error in
            if case ChannelError.connectTimeout = error {
                outcome.resolve(.failure(HostConnectionError.timedOut))
            } else {
                outcome.resolve(.failure(HostConnectionError.unreachable))
            }
        }

        do {
            try await outcome.value()
            return SSHConnection(channel: try await connecting.get(), timing: timing)
        } catch {
            created.withLock { $0 }?.close(promise: nil)
            connecting.whenSuccess { $0.close(promise: nil) }
            throw error
        }
    }

    private static func sshHandler(for channel: any Channel, loginHandler: LoginHandler) -> NIOSSHHandler {
        var configuration = SSHClientConfiguration(
            userAuthDelegate: loginHandler,
            serverAuthDelegate: loginHandler
        )
        configuration.maximumPacketSize = maximumPacketSize
        return NIOSSHHandler(
            role: .client(configuration),
            allocator: channel.allocator,
            inboundChildChannelInitializer: { child, _ in
                // The computer has no reason to open channels to the phone.
                child.eventLoop.makeFailedFuture(HostConnectionError.channelRefused)
            }
        )
    }

    /// Opens a channel that delivers data only when asked to, unless `autoRead` is on.
    func openChannel(
        _ type: SSHChannelType = .session,
        autoRead: Bool,
        within limit: Duration? = nil,
        makeHandlers: @escaping @Sendable () -> [any ChannelHandler]
    ) async throws -> any Channel {
        let opened = Deferred<any Channel>()
        eventLoop.execute {
            guard channel.isActive,
                let ssh = try? channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
            else {
                opened.resolve(.failure(HostConnectionError.closed))
                return
            }
            let promise = eventLoop.makePromise(of: (any Channel).self)
            promise.futureResult.whenComplete { result in
                switch result.flatMap(Self.checkPacketSize) {
                case .success(let child):
                    if !opened.resolve(.success(child)) { child.close(promise: nil) }
                case .failure(let error):
                    opened.resolve(.failure(Self.openingError(error)))
                }
            }
            ssh.createChannel(promise, channelType: type) { child, _ in
                child.eventLoop.makeCompletedFuture {
                    try child.syncOptions?.setOption(.allowRemoteHalfClosure, value: true)
                    try child.syncOptions?.setOption(.autoRead, value: autoRead)
                    try child.pipeline.syncOperations.addHandlers(makeHandlers())
                }
            }
        }
        return try await opened.value(within: limit ?? timing.channelLimit, on: eventLoop)
    }

    func close() async {
        channel.close(promise: nil)
        await waitUntilClosed()
    }

    func waitUntilClosed() async {
        try? await channel.closeFuture.get()
    }

    /// The library would try forever to send data to a computer that accepts packets of zero bytes.
    private static func checkPacketSize(of child: any Channel) -> Result<any Channel, any Error> {
        Result {
            let size = try child.syncOptions?.getOption(SSHChildChannelOptions.peerMaximumMessageLength)
            guard let size, size > 0 else {
                child.close(promise: nil)
                throw HostConnectionError.closed
            }
            return child
        }
    }

    private static func openingError(_ error: any Error) -> HostConnectionError {
        if let error = error as? NIOSSHError, error.type == .channelSetupRejected { return .channelRefused }
        return .closed
    }
}

extension Channel {
    /// Returns once the data has left the phone, so a fast sender waits for a slow computer.
    func send(_ data: ByteBuffer) async throws {
        let sent = Deferred<Void>()
        eventLoop.execute {
            guard self.isActive else {
                sent.resolve(.failure(HostConnectionError.closed))
                return
            }
            let promise = self.eventLoop.makePromise(of: Void.self)
            promise.futureResult.whenComplete { result in
                sent.resolve(result.mapError { _ in HostConnectionError.closed })
            }
            self.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(data)), promise: promise)
        }
        try await sent.value()
    }

    /// Sends a request such as "start a shell". A lost connection shows up in the channel's handler.
    func request(_ event: some Sendable) {
        eventLoop.execute {
            guard self.isActive else { return }
            self.triggerUserOutboundEvent(event, promise: nil)
        }
    }
}
