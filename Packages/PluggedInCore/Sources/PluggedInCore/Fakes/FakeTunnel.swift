#if DEBUG
    import Foundation

    /// A tunnel whose other end is played by a test.
    public final class FakeTunnel: Tunnel {
        private let incoming = AsyncStream.makeStream(of: Data.self)
        private let outgoing = AsyncStream.makeStream(of: Data.self)

        public init() {}

        public func receive() async throws -> Data? {
            var iterator = incoming.stream.makeAsyncIterator()
            return await iterator.next()
        }

        public func send(_ data: Data) async throws {
            if case .terminated = outgoing.continuation.yield(data) { throw HostConnectionError.closed }
        }

        public func close() async {
            incoming.continuation.finish()
            outgoing.continuation.finish()
        }

        // MARK: The computer's end

        public func receiveOnComputer() async -> Data? {
            var iterator = outgoing.stream.makeAsyncIterator()
            return await iterator.next()
        }

        public func sendFromComputer(_ data: Data) {
            incoming.continuation.yield(data)
        }

        public func closeOnComputer() {
            incoming.continuation.finish()
            outgoing.continuation.finish()
        }
    }
#endif
