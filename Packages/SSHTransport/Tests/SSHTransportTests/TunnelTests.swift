import Foundation
import NIOCore
import NIOPosix
import PluggedInCore
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct TunnelTests {
    @Test func movesDataBothWaysAndPassesOnTheEnd() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        #expect(phone.server.events == ["tunnel 127.0.0.1:\(service.port)"])

        let data = randomData(8 * 1024 * 1024)
        let received = try await exchange(data, with: tunnel.localPort)
        #expect(received.count == data.count)
        let isSame = received == data
        #expect(isSame)
        await tunnel.close()
    }

    /// The replies are still on their way when the local side ends, whatever the size.
    @Test(arguments: [1, 70_000, 1_000_000])
    func deliversRepliesAfterTheLocalSideEnds(size: Int) async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let session = try await phone.connect()
        for _ in 0..<10 {
            let tunnel = try await session.openTunnel(to: service.port)
            let data = randomData(size)
            let received = try await exchange(data, with: tunnel.localPort)
            #expect(received.count == size)
            let isSame = received == data
            #expect(isSame)
            await tunnel.close()
        }
    }

    @Test func acceptsOneConnection() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        let first = try await connect(to: tunnel.localPort)
        #expect(await eventually { await !isListening(tunnel.localPort) })
        #expect(first.isActive)
        await tunnel.close()
        try await first.closeFuture.get()
    }

    @Test func listensOnLoopbackOnly() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let tunnel = try await phone.connect().openTunnel(to: service.port)
        for address in try System.enumerateDevices().compactMap(\.address) {
            guard case .v4 = address, let ip = address.ipAddress, !ip.hasPrefix("127.") else { continue }
            #expect(await !isListening(tunnel.localPort, on: ip), "Reachable through \(ip)")
        }
        #expect(await isListening(tunnel.localPort))
        await tunnel.close()
    }

    @Test func closingStopsListening() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let session = try await phone.connect()
        let closed = try await session.openTunnel(to: service.port)
        await closed.close()
        #expect(await eventually { await !isListening(closed.localPort) })

        let orphaned = try await session.openTunnel(to: service.port)
        await session.close()
        #expect(await eventually { await !isListening(orphaned.localPort) })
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

    @Test func theComputerClosingEndsTheLocalConnection() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let service = try await EchoService()
        defer { service.stop() }
        let session = try await phone.connect()
        let tunnel = try await session.openTunnel(to: service.port)
        let local = try await connect(to: tunnel.localPort)
        phone.server.dropConnections()
        try await local.closeFuture.get()
    }

    private func connect(to port: NetworkPort, on address: String = "127.0.0.1") async throws -> any Channel {
        try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(.milliseconds(500))
            .connect(host: address, port: Int(port.rawValue)).get()
    }

    private func isListening(_ port: NetworkPort, on address: String = "127.0.0.1") async -> Bool {
        guard let channel = try? await connect(to: port, on: address) else { return false }
        try? await channel.close()
        return true
    }

    /// Sends the data, ends the output, and returns what comes back until the other side ends too.
    private func exchange(_ data: Data, with port: NetworkPort) async throws -> Data {
        let received = Deferred<Data>()
        let channel = try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .channelOption(.allowRemoteHalfClosure, value: true)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(Collector(received))
                }
            }
            .connect(host: "127.0.0.1", port: Int(port.rawValue)).get()
        channel.writeAndFlush(ByteBuffer(bytes: data), promise: nil)
        channel.close(mode: .output, promise: nil)
        return try await received.value()
    }
}

private final class Collector: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private let result: Deferred<Data>
    private var data = Data()

    init(_ result: Deferred<Data>) { self.result = result }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        self.data.append(contentsOf: unwrapInboundIn(data).readableBytesView)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if case ChannelEvent.inputClosed = event { result.resolve(.success(data)) }
    }

    func channelInactive(context: ChannelHandlerContext) { result.resolve(.success(data)) }
}

private struct EchoService {
    let port: NetworkPort
    private let listener: any Channel

    init() async throws {
        listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelOption(.allowRemoteHalfClosure, value: true)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(Echo())
                }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        guard let port = listener.localAddress?.port.flatMap(NetworkPort.init) else {
            throw HostConnectionError.closed
        }
        self.port = port
    }

    func stop() { listener.close(promise: nil) }

    private final class Echo: ChannelInboundHandler {
        typealias InboundIn = ByteBuffer
        private var lastWrite: EventLoopFuture<Void>?

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            lastWrite = context.writeAndFlush(data)
        }

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            guard case ChannelEvent.inputClosed = event else { return }
            // Closing sooner would drop what a slow reader hasn't taken yet.
            let written = lastWrite ?? context.eventLoop.makeSucceededVoidFuture()
            written.whenComplete { [channel = context.channel] _ in channel.close(promise: nil) }
        }
    }
}
