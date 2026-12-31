import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import PluggedInCore
import Synchronization

@testable import SSHTransport

/// What the test server does with a command.
struct ExecReply: Sendable {
    var output = Data()
    var error = Data()
    var status: Int? = 0
    var signal: String?
    /// Never finishes, like a command that waits for something.
    var hangs = false
}

/// An SSH server inside the test process.
final class TestSSHServer: Sendable {
    struct Behavior: Sendable {
        var password: String?
        var authorizedKeys: Set<String> = []
        var refusesTunnels = false
        var refusesSessions = false
        var refusesRequests = false
        var exec: @Sendable (_ command: String, _ input: Data) -> ExecReply = { _, _ in ExecReply() }
        /// Answers an SFTP packet instead of the file server.
        var sftp: (@Sendable (_ packet: ByteBuffer) -> [ByteBuffer]?)?
        var sftpRoot: URL?
    }

    private struct State {
        var behavior: Behavior
        var logins: [String] = []
        var events: [String] = []
        var connections: [any Channel] = []
    }

    let hostKey = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey())
    private let state: Mutex<State>
    private let listener = Mutex<(any Channel)?>(nil)

    var fingerprint: HostKeyFingerprint { get throws { try hostKeyFingerprint(of: hostKey) } }
    /// Every credential a client sent.
    var logins: [String] { state.withLock { $0.logins } }
    var events: [String] { state.withLock { $0.events } }
    var behavior: Behavior { state.withLock { $0.behavior } }

    init(_ behavior: Behavior = Behavior()) async throws {
        state = Mutex(State(behavior: behavior))
        let channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { [self] channel in
                state.withLock { $0.connections.append(channel) }
                return channel.eventLoop.makeCompletedFuture {
                    let configuration = SSHServerConfiguration(hostKeys: [hostKey], userAuthDelegate: self)
                    try channel.pipeline.syncOperations.addHandler(
                        NIOSSHHandler(
                            role: .server(configuration),
                            allocator: channel.allocator,
                            inboundChildChannelInitializer: { [self] in accept($0, $1) }
                        )
                    )
                }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        listener.withLock { $0 = channel }
    }

    func host(platform: HostPlatform = .linux) throws -> Host {
        let port = listener.withLock { $0?.localAddress?.port }.flatMap(NetworkPort.init)
        guard let port, let address = HostAddress("127.0.0.1") else { throw HostConnectionError.closed }
        return Host(name: "Test", address: address, port: port, username: "ana", platform: platform)
    }

    func update(_ change: (inout Behavior) -> Void) { state.withLock { change(&$0.behavior) } }
    func record(_ event: String) { state.withLock { $0.events.append(event) } }

    func dropConnections() {
        for connection in state.withLock({ $0.connections }) { connection.close(promise: nil) }
    }

    func stop() {
        listener.withLock { $0 }?.close(promise: nil)
        dropConnections()
    }

    private func accept(_ channel: any Channel, _ type: SSHChannelType) -> EventLoopFuture<Void> {
        let behavior = behavior
        switch type {
        case .session where !behavior.refusesSessions:
            return channel.eventLoop.makeCompletedFuture {
                try channel.syncOptions?.setOption(.allowRemoteHalfClosure, value: true)
                try channel.pipeline.syncOperations.addHandler(TestSessionHandler(server: self))
            }
        case .directTCPIP(let target) where !behavior.refusesTunnels:
            record("tunnel \(target.targetHost):\(target.targetPort)")
            let bound = NIOLoopBound(channel, eventLoop: channel.eventLoop)
            return ClientBootstrap(group: channel.eventLoop)
                .channelOption(.allowRemoteHalfClosure, value: true)
                .connect(host: target.targetHost, port: target.targetPort)
                .flatMapThrowing { socket in
                    let channel = bound.value
                    try channel.syncOptions?.setOption(.allowRemoteHalfClosure, value: true)
                    try channel.pipeline.syncOperations.addHandlers([
                        TunnelDataCodec(), Forwarder(to: socket),
                    ])
                    try socket.pipeline.syncOperations.addHandler(Forwarder(to: channel))
                }
        default:
            return channel.eventLoop.makeFailedFuture(HostConnectionError.channelRefused)
        }
    }
}

func hostKeyFingerprint(of key: NIOSSHPrivateKey) throws -> HostKeyFingerprint {
    guard let key = HostKey(key.publicKey) else { throw HostConnectionError.closed }
    return key.fingerprint
}

extension TestSSHServer: NIOSSHServerUserAuthenticationDelegate {
    var supportedAuthenticationMethods: NIOSSHAvailableUserAuthenticationMethods { [.publicKey, .password] }

    func requestReceived(
        request: NIOSSHUserAuthenticationRequest,
        responsePromise: EventLoopPromise<NIOSSHUserAuthenticationOutcome>
    ) {
        let accepted = state.withLock { state in
            switch request.request {
            case .password(let offer):
                state.logins.append("\(request.username) password \(offer.password)")
                return offer.password == state.behavior.password
            case .publicKey(let offer):
                let key = String(openSSHPublicKey: offer.publicKey)
                state.logins.append("\(request.username) key \(key)")
                return state.behavior.authorizedKeys.contains(key)
            default:
                state.logins.append("other")
                return false
            }
        }
        responsePromise.succeed(accepted ? .success : .failure)
    }
}

private final class Forwarder: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer

    private let target: any Channel
    private var finished: EventLoopFuture<Void>?

    init(to target: any Channel) { self.target = target }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        target.writeAndFlush(unwrapInboundIn(data), promise: nil)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if case ChannelEvent.inputClosed = event { finish() }
    }

    func channelInactive(context: ChannelHandlerContext) {
        finish().whenComplete { [target] _ in target.close(promise: nil) }
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) { context.close(promise: nil) }

    /// Closing at once would drop data that is still waiting to be sent.
    @discardableResult
    private func finish() -> EventLoopFuture<Void> {
        let future = finished ?? target.close(mode: .output)
        finished = future
        return future
    }
}

private final class TestSessionHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private enum Mode {
        case idle
        case exec(String)
        case shell
        case sftp(TestSFTPServer)
    }

    private let server: TestSSHServer
    private var mode = Mode.idle
    private var hasTerminal = false
    private var input = Data()

    init(server: TestSSHServer) { self.server = server }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        let channel = context.channel
        switch event {
        case let event as SSHChannelRequestEvent.ExecRequest:
            guard confirm(channel) else { return }
            mode = .exec(event.command)
            // Nothing closes the input of a terminal.
            if hasTerminal { run(event.command, on: channel) }
        case let event as SSHChannelRequestEvent.PseudoTerminalRequest:
            hasTerminal = true
            server.record("pty \(event.term) \(event.terminalCharacterWidth)x\(event.terminalRowHeight)")
            _ = confirm(channel)
        case let event as SSHChannelRequestEvent.WindowChangeRequest:
            server.record("resize \(event.terminalCharacterWidth)x\(event.terminalRowHeight)")
        case is SSHChannelRequestEvent.ShellRequest:
            if confirm(channel) { mode = .shell }
        case let event as SSHChannelRequestEvent.SignalRequest:
            server.record("signal \(event.signal)")
        case is SSHChannelRequestEvent.SubsystemRequest:
            guard confirm(channel) else { return }
            mode = .sftp(TestSFTPServer(root: server.behavior.sftpRoot))
        case ChannelEvent.inputClosed:
            if case .exec(let command) = mode { run(command, on: channel) }
        default:
            break
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard case .byteBuffer(let bytes) = unwrapInboundIn(data).data else { return }
        let channel = context.channel
        switch mode {
        case .idle: break
        case .exec: input.append(contentsOf: bytes.readableBytesView)
        case .shell: type(String(buffer: bytes), on: channel)
        case .sftp(let files):
            for reply in files.receive(bytes, overriding: server.behavior.sftp) { write(reply, to: channel) }
        }
    }

    func channelInactive(context: ChannelHandlerContext) { server.record("closed") }

    private func confirm(_ channel: any Channel) -> Bool {
        let accepts = !server.behavior.refusesRequests
        if accepts {
            channel.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
        } else {
            channel.triggerUserOutboundEvent(ChannelFailureEvent(), promise: nil)
        }
        return accepts
    }

    private func run(_ command: String, on channel: any Channel) {
        let reply = server.behavior.exec(command, input)
        write(ByteBuffer(bytes: reply.output), to: channel)
        write(ByteBuffer(bytes: reply.error), type: .stdErr, to: channel)
        guard !reply.hangs else { return }
        if let signal = reply.signal {
            channel.triggerUserOutboundEvent(
                SSHChannelRequestEvent.ExitSignal(
                    signalName: signal,
                    errorMessage: "",
                    language: "",
                    dumpedCore: false
                ),
                promise: nil
            )
        } else if let status = reply.status {
            channel.triggerUserOutboundEvent(
                SSHChannelRequestEvent.ExitStatus(exitStatus: status),
                promise: nil
            )
        }
        finish(channel)
    }

    private func type(_ text: String, on channel: any Channel) {
        switch text {
        case "exit": finish(channel)
        case "flood":
            for _ in 0..<(16 * 1024) { write(ByteBuffer(repeating: 0x78, count: 1024), to: channel) }
            channel.closeFuture.whenComplete { [server] _ in server.record("flood ended") }
        default: write(ByteBuffer(string: text), to: channel)
        }
    }

    private func finish(_ channel: any Channel) {
        let promise = channel.eventLoop.makePromise(of: Void.self)
        promise.futureResult.whenComplete { _ in channel.close(promise: nil) }
        channel.close(mode: .output, promise: promise)
    }

    private func write(
        _ bytes: ByteBuffer,
        type: SSHChannelData.DataType = .channel,
        to channel: any Channel
    ) {
        guard bytes.readableBytes > 0 else { return }
        channel.writeAndFlush(SSHChannelData(type: type, data: .byteBuffer(bytes)), promise: nil)
    }
}

/// Lets the server treat an SSH channel like a plain connection.
private final class TunnelDataCodec: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard case .byteBuffer(let bytes) = unwrapInboundIn(data).data else { return }
        context.fireChannelRead(wrapInboundOut(bytes))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let message = SSHChannelData(type: .channel, data: .byteBuffer(unwrapOutboundIn(data)))
        context.write(wrapOutboundOut(message), promise: promise)
    }
}
