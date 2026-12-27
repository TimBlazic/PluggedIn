import CryptoKit
import Foundation
import NIOCore
import NIOEmbedded
import NIOPosix
import NIOSSH
import PluggedInCore
import Synchronization
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct ConnectionTests {
    @Test func logsInWithTheDeviceKeyOnly() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let session = try await phone.connect()
        #expect(phone.server.logins.count == 1)
        #expect(phone.server.logins.first?.hasPrefix("ana key ecdsa-sha2-nistp256 ") == true)
        await session.close()
    }

    @Test func refusesAnUnknownComputerBeforeOfferingTheKey() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        await phone.trust.removePins(for: phone.host.id)
        let presented = try phone.server.fingerprint
        await #expect(throws: HostTrustError.unknownHost(presented: presented)) { try await phone.connect() }
        #expect(await neverReceivesALogin(phone.server))
    }

    @Test func refusesAChangedKeyBeforeOfferingTheKey() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let other = try hostKeyFingerprint(of: NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey()))
        await phone.trust.pin([other], for: phone.host.id)
        let presented = try phone.server.fingerprint
        await #expect(throws: HostTrustError.keyChanged(presented: presented)) { try await phone.connect() }
        #expect(await neverReceivesALogin(phone.server))
    }

    @Test func waitsForASlowKeyCheckBeforeOfferingTheKey() async throws {
        struct SlowTrustStore: HostTrustStore {
            let server: TestSSHServer
            let loginsDuringCheck: Deferred<Int>
            func verify(_ key: HostKey, for host: Host.ID) async throws {
                try await Task.sleep(for: .milliseconds(300))
                loginsDuringCheck.resolve(.success(server.logins.count))
            }
            func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) {}
            func isPaired(_ host: Host.ID) -> Bool { true }
            func removePins(for host: Host.ID) {}
        }
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let logins = Deferred<Int>()
        let trust = SlowTrustStore(server: phone.server, loginsDuringCheck: logins)
        let session = try await SSHConnector(trust: trust, credentials: phone.credentials).connect(
            to: phone.host
        )
        #expect(try await logins.value() == 0)
        await session.close()
    }

    @Test func readsTheHostKeyWithoutLoggingIn() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        #expect(try await phone.connector.hostKey(of: phone.host).fingerprint == phone.server.fingerprint)
        #expect(await neverReceivesALogin(phone.server))
    }

    @Test func reportsARefusedLogin() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        phone.server.update { $0.authorizedKeys = [] }
        await #expect(throws: HostConnectionError.authenticationFailed) { try await phone.connect() }
        #expect(phone.server.logins.count == 1)
    }

    @Test func reportsACancelledFaceID() async throws {
        struct LockedCredentials: CredentialStore {
            func signingKey() throws -> DeviceSigningKey { throw OwnerAuthenticationError.cancelled }
            func screenCredential(for host: Host.ID) -> ScreenCredential? { nil }
            func setScreenCredential(_ credential: ScreenCredential, for host: Host.ID) {}
            func removeCredentials(for host: Host.ID) {}
        }
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let connector = SSHConnector(trust: phone.trust, credentials: LockedCredentials())
        await #expect(throws: OwnerAuthenticationError.cancelled) {
            try await connector.connect(to: phone.host)
        }
    }

    @Test func reportsAClosedPort() async throws {
        let phone = try await PairedPhone()
        phone.server.stop()
        try await Task.sleep(for: .milliseconds(100))
        await #expect(throws: HostConnectionError.unreachable) { try await phone.connect() }
    }

    @Test func givesUpOnSomethingThatIsNotAnSSHServer() async throws {
        let server = try await RawServer { channel in
            channel.writeAndFlush(ByteBuffer(string: "HTTP/1.1 400 Bad Request\r\n\r\n"), promise: nil)
            channel.close(promise: nil)
        }
        defer { server.stop() }
        let connector = SSHConnector(trust: InMemoryTrustStore(), credentials: InMemoryCredentialStore())
        await #expect(throws: HostConnectionError.closed) { try await connector.hostKey(of: server.host()) }
    }

    @Test func survivesRandomBytesInsteadOfAKeyExchange() async throws {
        for _ in 0..<50 {
            let server = try await RawServer { channel in
                var bytes = ByteBuffer(string: "SSH-2.0-Noise\r\n")
                bytes.writeBytes(randomData(Int.random(in: 1...4096)))
                channel.writeAndFlush(bytes).whenComplete { _ in
                    channel.eventLoop.scheduleTask(in: .milliseconds(20)) { channel.close(promise: nil) }
                }
            }
            defer { server.stop() }
            let connector = SSHConnector(trust: InMemoryTrustStore(), credentials: InMemoryCredentialStore())
            await #expect(throws: HostConnectionError.closed) {
                try await connector.hostKey(of: server.host())
            }
        }
    }

    @Test func cancellingClosesTheConnection() async throws {
        let closed = Deferred<Void>()
        let server = try await RawServer { channel in
            channel.closeFuture.whenComplete { _ in closed.resolve(.success(())) }
        }
        defer { server.stop() }
        let connector = SSHConnector(trust: InMemoryTrustStore(), credentials: InMemoryCredentialStore())
        let attempt = Task { try await connector.connect(to: server.host()) }
        try await Task.sleep(for: .milliseconds(200))
        attempt.cancel()
        await #expect(throws: CancellationError.self) { try await attempt.value }
        try await closed.value()
    }

    @Test func everyWaiterLearnsThatTheConnectionEnded() async throws {
        let phone = try await PairedPhone()
        defer { phone.server.stop() }
        let session = try await phone.connect()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { await session.waitUntilClosed() } }
            phone.server.dropConnections()
        }
        await session.waitUntilClosed()
        await #expect(throws: HostConnectionError.closed) { try await session.run(.program("true")) }
        await #expect(throws: HostConnectionError.closed) { try await session.openFiles() }
    }

    @Test func noticesAComputerThatStoppedAnswering() async throws {
        var timing = SSHConnection.Timing()
        // Other tests can keep the server's threads busy for a second or two on a slow machine.
        timing.keepAliveInterval = .milliseconds(1500)
        let phone = try await PairedPhone(timing: timing)
        defer { phone.server.stop() }
        let proxy = try await Proxy(to: phone.host)
        defer { proxy.stop() }
        let session = try await phone.connector.connect(to: proxy.host)

        try await Task.sleep(for: .seconds(7))
        #expect(try await session.run(.program("true")).isSuccess, "An idle connection must survive")

        proxy.isFrozen.withLock { $0 = true }
        let start = ContinuousClock.now
        await session.waitUntilClosed()
        #expect(ContinuousClock.now - start < .seconds(15))
    }

    /// The library loses data that is sent while the keys are renewed.
    @Test func renewingTheEncryptionKeysEndsTheConnection() async throws {
        let channel = NIOAsyncTestingChannel()
        let key = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey()).publicKey
        let present = { @Sendable in
            try await channel.testingEventLoop.executeInContext {
                let handler = try channel.pipeline.syncOperations.handler(type: LoginHandler.self)
                let promise = channel.eventLoop.makePromise(of: Void.self)
                handler.validateHostKey(hostKey: key, validationCompletePromise: promise)
                return promise.futureResult
            }.get()
        }
        try await channel.testingEventLoop.executeInContext {
            try channel.pipeline.syncOperations.addHandler(
                LoginHandler(
                    username: "ana",
                    login: .password(Secret("")),
                    checkHostKey: { _ in },
                    outcome: Deferred(),
                    eventLoop: channel.eventLoop
                )
            )
        }
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 22))

        try await present()
        #expect(channel.isActive)
        await #expect(throws: HostConnectionError.closed) { try await present() }
        try await channel.closeFuture.get()
    }

    private func neverReceivesALogin(_ server: TestSSHServer) async -> Bool {
        try? await Task.sleep(for: .milliseconds(100))
        return server.logins.isEmpty
    }
}

/// Accepts connections and hands them to a closure.
struct RawServer {
    private let channel: any Channel

    init(_ accept: @escaping @Sendable (any Channel) -> Void) async throws {
        channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { child in
                child.eventLoop.execute { accept(child) }
                return child.eventLoop.makeSucceededVoidFuture()
            }
            .bind(host: "127.0.0.1", port: 0).get()
    }

    func host() throws -> Host {
        guard let port = channel.localAddress?.port.flatMap(NetworkPort.init),
            let address = HostAddress("127.0.0.1")
        else { throw HostConnectionError.closed }
        return Host(name: "Raw", address: address, port: port, username: "ana", platform: .linux)
    }

    func stop() { channel.close(promise: nil) }
}

/// Passes bytes to a server until it is frozen, which looks like a computer that lost its network.
private final class Proxy: Sendable {
    let host: Host
    let isFrozen: Mutex<Bool>
    private let listener: any Channel

    init(to target: Host) async throws {
        let relay = Relay()
        listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { inbound in
                let bound = NIOLoopBound(inbound, eventLoop: inbound.eventLoop)
                return ClientBootstrap(group: inbound.eventLoop)
                    .connect(host: target.address.rawValue, port: Int(target.port.rawValue))
                    .flatMapThrowing { outbound in
                        let inbound = bound.value
                        try inbound.pipeline.syncOperations.addHandler(Pipe(outbound, relay))
                        try outbound.pipeline.syncOperations.addHandler(Pipe(inbound, relay))
                    }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        isFrozen = Mutex(false)
        guard let port = listener.localAddress?.port.flatMap(NetworkPort.init) else {
            throw HostConnectionError.closed
        }
        var host = target
        host.port = port
        self.host = host
        relay.proxy.withLock { $0 = self }
    }

    func stop() { listener.close(promise: nil) }

    private final class Relay: Sendable {
        let proxy = Mutex<Proxy?>(nil)
        var isFrozen: Bool { proxy.withLock { $0 }?.isFrozen.withLock { $0 } ?? false }
    }

    private final class Pipe: ChannelInboundHandler {
        typealias InboundIn = ByteBuffer
        private let target: any Channel
        private let relay: Relay

        init(_ target: any Channel, _ relay: Relay) {
            self.target = target
            self.relay = relay
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            guard !relay.isFrozen else { return }
            target.writeAndFlush(unwrapInboundIn(data), promise: nil)
        }
    }
}
