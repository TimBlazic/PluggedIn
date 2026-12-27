import LocalAuthentication
import NIOCore
import NIOSSH
import PluggedInCore

enum Login: Sendable {
    case password(Secret)
    /// The key is requested only after the computer has proved its identity.
    case key(@Sendable () async throws -> DeviceSigningKey)
}

typealias HostKeyCheck = @Sendable (HostKey) async throws -> Void

/// Checks the computer's key, then logs in, and closes the connection when either fails.
final class LoginHandler: ChannelInboundHandler {
    typealias InboundIn = Any

    /// How long the computer may take to present its key, and again to answer the login.
    private static let replyLimit = TimeAmount.seconds(20)

    private let username: String
    private let login: Login
    private let checkHostKey: HostKeyCheck
    private let outcome: Deferred<Void>
    private let eventLoop: any EventLoop

    private var hostKey: NIOSSHPublicKey?
    private var hasOfferedLogin = false
    private var isSigning = false
    private var timer: Scheduled<Void>?
    private var channel: (any Channel)?

    init(
        username: String,
        login: Login,
        checkHostKey: @escaping HostKeyCheck,
        outcome: Deferred<Void>,
        eventLoop: any EventLoop
    ) {
        self.username = username
        self.login = login
        self.checkHostKey = checkHostKey
        self.outcome = outcome
        self.eventLoop = eventLoop
    }

    func handlerAdded(context: ChannelHandlerContext) {
        channel = context.channel
    }

    func channelActive(context: ChannelHandlerContext) {
        startTimer()
        context.fireChannelActive()
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent {
            timer?.cancel()
            startKeepAlive(context: context)
            outcome.resolve(.success(()))
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        outcome.resolve(.failure(isSigning ? Self.signingError(error) : HostConnectionError.closed))
        context.close(promise: nil)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        channel = nil
        timer?.cancel()
        outcome.resolve(.failure(HostConnectionError.closed))
    }

    private func startTimer() {
        timer?.cancel()
        guard let channel else { return }
        timer = eventLoop.scheduleTask(in: Self.replyLimit) { [outcome] in
            outcome.resolve(.failure(HostConnectionError.timedOut))
            channel.close(promise: nil)
        }
    }

    private func startKeepAlive(context: ChannelHandlerContext) {
        let pipeline = context.pipeline.syncOperations
        guard let handler = try? pipeline.handler(type: KeepAliveHandler.self),
            let handlerContext = try? pipeline.context(handler: handler)
        else { return }
        handler.start(context: handlerContext)
    }

    /// Signing happens on this phone, so its errors say nothing about the computer.
    private static func signingError(_ error: any Error) -> any Error {
        switch error {
        case let error as OwnerAuthenticationError: error
        case LAError.userCancel, LAError.appCancel, LAError.systemCancel: OwnerAuthenticationError.cancelled
        default: OwnerAuthenticationError.failed
        }
    }
}

extension LoginHandler: NIOSSHClientServerAuthenticationDelegate {
    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise promise: EventLoopPromise<Void>
    ) {
        guard self.hostKey == nil else {
            // The computer is renewing the encryption keys. The library drops what the app sends meanwhile,
            // so a file could arrive with a gap. Starting over is the only safe way until that is fixed:
            // https://github.com/apple/swift-nio-ssh/issues/250
            promise.fail(HostConnectionError.closed)
            channel?.close(promise: nil)
            return
        }
        guard let presented = HostKey(hostKey) else {
            promise.fail(HostConnectionError.closed)
            return
        }

        promise.futureResult.assumeIsolated().whenComplete { result in
            switch result {
            case .success: self.hostKey = hostKey
            case .failure(let error): self.outcome.resolve(.failure(error))
            }
        }
        promise.completeWithTask { [checkHostKey] in try await checkHostKey(presented) }
    }
}

extension LoginHandler: NIOSSHClientUserAuthenticationDelegate {
    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise promise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        guard hostKey != nil, !hasOfferedLogin else {
            outcome.resolve(.failure(HostConnectionError.authenticationFailed))
            promise.fail(HostConnectionError.authenticationFailed)
            return
        }
        hasOfferedLogin = true
        // The owner may take their time with Face ID.
        timer?.cancel()

        switch login {
        case .password(let password):
            guard let text = password.revealText() else {
                outcome.resolve(.failure(HostConnectionError.authenticationFailed))
                promise.fail(HostConnectionError.authenticationFailed)
                return
            }
            offer(.password(.init(password: text)), through: promise)
        case .key(let signingKey):
            let handler = NIOLoopBound(self, eventLoop: eventLoop)
            eventLoop.makeFutureWithTask { try await signingKey() }.whenComplete { result in
                switch result {
                case .success(let key):
                    let offer = NIOSSHUserAuthenticationOffer.Offer.PrivateKey(
                        privateKey: NIOSSHPrivateKey(key)
                    )
                    handler.value.offer(.privateKey(offer), through: promise)
                case .failure(let error):
                    handler.value.outcome.resolve(.failure(error))
                    promise.fail(error)
                }
            }
        }
    }

    /// The library signs while the promise completes, which shows Face ID and blocks the event loop.
    private func offer(
        _ offer: NIOSSHUserAuthenticationOffer.Offer,
        through promise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        isSigning = true
        promise.succeed(NIOSSHUserAuthenticationOffer(username: username, serviceName: "", offer: offer))
        isSigning = false
        startTimer()
    }
}
