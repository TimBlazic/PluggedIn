#if DEBUG
    import Foundation
    import Synchronization

    /// Connects to nothing, for previews, tests and the app's demo mode.
    public final class FakeHostConnector: HostConnecting, HostPairing, HostReachabilityChecking {
        public typealias CommandHandler = @Sendable (Host, RemoteCommand) throws -> CommandResult

        private let handler: CommandHandler
        private let offline: Set<Host.ID>
        private let trust: (any HostTrustStore)?
        private let sessions = Mutex<[FakeHostSession]>([])

        public init(
            offline: Set<Host.ID> = [],
            trust: (any HostTrustStore)? = nil,
            handler: @escaping CommandHandler = { _, _ in CommandResult(exitStatus: 0) }
        ) {
            self.offline = offline
            self.trust = trust
            self.handler = handler
        }

        /// Every session opened so far, oldest first.
        public var openedSessions: [FakeHostSession] { sessions.withLock { $0 } }

        public func connect(to host: Host) async throws -> any HostSession {
            let session = FakeHostSession { [handler] in try handler(host, $0) }
            sessions.withLock { $0.append(session) }
            return session
        }

        /// The key this fake presents for a computer.
        public static func key(of host: Host) -> HostKey {
            HostKey(wireFormat: Data(host.id.uuidString.utf8))
        }

        public func hostKey(of host: Host) async throws -> HostKey {
            Self.key(of: host)
        }

        public func pair(
            _ host: Host,
            expecting fingerprints: Set<HostKeyFingerprint>,
            password: Secret
        ) async throws {
            try await pair(host, expecting: fingerprints)
        }

        public func pair(_ host: Host, expecting fingerprints: Set<HostKeyFingerprint>) async throws {
            let presented = try await hostKey(of: host).fingerprint
            guard fingerprints.contains(presented) else {
                throw HostTrustError.unknownHost(presented: presented)
            }
            try await trust?.pin(fingerprints, for: host.id)
        }

        public func reachability(of host: Host) async -> HostReachability {
            offline.contains(host.id) ? .offline : .online
        }
    }

    public final class FakeHostSession: HostSession {
        private struct State {
            var isClosed = false
            var waiters: [CheckedContinuation<Void, Never>] = []
        }

        private let handler: @Sendable (RemoteCommand) throws -> CommandResult
        private let state = Mutex(State())

        public init(handler: @escaping @Sendable (RemoteCommand) throws -> CommandResult) {
            self.handler = handler
        }

        public var isClosed: Bool { state.withLock { $0.isClosed } }

        public func run(_ command: RemoteCommand) async throws -> CommandResult {
            guard !isClosed else { throw HostConnectionError.closed }
            return try handler(command)
        }

        public func openShell(
            size: TerminalSize,
            running command: RemoteCommand?
        ) async throws -> any ShellChannel {
            guard !isClosed else { throw HostConnectionError.closed }
            return EchoShell()
        }

        public func openTunnel(to port: NetworkPort) async throws -> any Tunnel {
            guard !isClosed else { throw HostConnectionError.closed }
            return FakeTunnel()
        }

        public func openFiles() async throws -> any RemoteFileSystem {
            guard !isClosed else { throw HostConnectionError.closed }
            return InMemoryFileSystem.demo
        }

        public func waitUntilClosed() async {
            await withCheckedContinuation { continuation in
                let isClosed = state.withLock { state in
                    if !state.isClosed { state.waiters.append(continuation) }
                    return state.isClosed
                }
                if isClosed { continuation.resume() }
            }
        }

        public func close() async {
            let waiters = state.withLock { state in
                state.isClosed = true
                defer { state.waiters = [] }
                return state.waiters
            }
            for waiter in waiters { waiter.resume() }
        }
    }

    /// Sends every byte straight back.
    public final class EchoShell: ShellChannel {
        public let output: AsyncThrowingStream<Data, any Error>
        private let continuation: AsyncThrowingStream<Data, any Error>.Continuation

        public init(greeting: String = "Plugged In demo shell\r\n$ ") {
            (output, continuation) = AsyncThrowingStream.makeStream()
            continuation.yield(Data(greeting.utf8))
        }

        public func send(_ input: Data) async throws { continuation.yield(input) }
        public func resize(to size: TerminalSize) async throws {}
        public func close() async { continuation.finish() }
    }
#endif
