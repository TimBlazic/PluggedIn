import Foundation
import NIOCore
import NIOPosix
import PluggedInCore
import Synchronization
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct TunnelTests {
    @Test func movesDataBothWays() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        #expect(phone.server.events == ["tunnel 127.0.0.1:\(service.port)"])

        let data = randomData(8 * 1024 * 1024)
        async let sending: Void = tunnel.send(data)
        var received = Data()
        while received.count < data.count, let chunk = try await tunnel.receive() { received += chunk }
        try await sending
        let isSame = received == data
        #expect(isSame)
        await tunnel.close()
    }

    @Test func deliversWhatTheComputerSentBeforeItClosed() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let greeting = randomData(1_000_000)
        let service = try await EchoService(greeting: greeting)
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        var received = Data()
        while let chunk = try await tunnel.receive() { received += chunk }
        let isSame = received == greeting
        #expect(isSame)
    }

    @Test func closingEndsAWaitingReader() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        let reader = Task { try await tunnel.receive() }
        try await Task.sleep(for: .milliseconds(50))
        await tunnel.close()
        #expect(try await reader.value == nil)
        #expect(await eventually { service.openConnections == 0 })
        await #expect(throws: HostConnectionError.closed) { try await tunnel.send(Data("x".utf8)) }
    }

    @Test func reportsAPortNobodyListensOn() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        service.stop()
        try await Task.sleep(for: .milliseconds(100))
        let session = try await phone.connect()
        await #expect(throws: HostConnectionError.channelRefused) {
            try await session.openTunnel(to: service.port)
        }
    }

    @Test func aLostConnectionThrows() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        phone.server.dropConnections()
        await #expect(throws: HostConnectionError.closed) { try await tunnel.receive() }
        await #expect(throws: HostConnectionError.closed) { try await tunnel.send(Data("x".utf8)) }
    }
}

/// Sends every byte back, or a greeting and then the end.
private final class EchoService: Sendable {
    let port: NetworkPort
    private let listener: any Channel
    private let count: ConnectionCount

    var openConnections: Int { count.value.withLock { $0 } }

    init(greeting: Data? = nil) async throws {
        let count = ConnectionCount()
        listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(Echo(greeting: greeting, count: count))
                }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        guard let port = listener.localAddress?.port.flatMap(NetworkPort.init) else {
            throw HostConnectionError.closed
        }
        self.port = port
        self.count = count
    }

    func stop() { listener.close(promise: nil) }
}

private final class ConnectionCount: Sendable {
    let value = Mutex(0)
}

private final class Echo: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private let greeting: Data?
    private let count: ConnectionCount

    init(greeting: Data?, count: ConnectionCount) {
        self.greeting = greeting
        self.count = count
    }

    func channelActive(context: ChannelHandlerContext) {
        count.value.withLock { $0 += 1 }
        guard let greeting else { return }
        context.writeAndFlush(NIOAny(ByteBuffer(bytes: greeting))).whenComplete {
            [channel = context.channel] _ in channel.close(promise: nil)
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.writeAndFlush(data, promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        count.value.withLock { $0 -= 1 }
    }
}
