#if FREERDP
    import Foundation
    import PluggedInCore

    /// Connects FreeRDP, which needs a socket, to a tunnel.
    ///
    /// The two sockets are connected to each other from the start and have no address, so no other app can
    /// reach them.
    final class SocketBridge: Sendable {
        /// FreeRDP's end. It stays open until ``close()``.
        let engineSocket: Int32

        private let io: DispatchIO
        private let tasks: [Task<Void, Never>]

        private static let bufferSize: Int32 = 256 * 1024

        init(to tunnel: any Tunnel) throws {
            var sockets: [Int32] = [-1, -1]
            guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else {
                throw HostConnectionError.closed
            }
            for socket in sockets {
                // Writing to a closed end would otherwise end the app.
                Self.set(SO_NOSIGPIPE, to: 1, on: socket)
                Self.set(SO_SNDBUF, to: Self.bufferSize, on: socket)
                Self.set(SO_RCVBUF, to: Self.bufferSize, on: socket)
            }
            engineSocket = sockets[0]

            let queue = DispatchQueue(label: "RDP socket")
            let bridgeSocket = sockets[1]
            let io = DispatchIO(type: .stream, fileDescriptor: bridgeSocket, queue: queue) { _ in
                Darwin.close(bridgeSocket)
            }
            io.setLimit(lowWater: 1)
            self.io = io

            let (fromEngine, continuation) = AsyncStream.makeStream(of: Data.self)
            io.read(offset: 0, length: .max, queue: queue) { isDone, data, _ in
                if let data, !data.isEmpty { continuation.yield(Data(data)) }
                if isDone { continuation.finish() }
            }
            tasks = [
                Task {
                    for await data in fromEngine {
                        guard (try? await tunnel.send(data)) != nil else { break }
                    }
                },
                Task {
                    while let data = try? await tunnel.receive() {
                        guard await io.write(data, on: queue) else { return }
                    }
                    // FreeRDP then notices the end after it has read everything.
                    // The socket is closed on this queue too, and the number is -1 from then on.
                    queue.async { _ = shutdown(io.fileDescriptor, SHUT_WR) }
                },
            ]
        }

        func close() {
            for task in tasks { task.cancel() }
            io.close(flags: .stop)
            Darwin.close(engineSocket)
        }

        private static func set(_ option: Int32, to value: Int32, on socket: Int32) {
            var value = value
            setsockopt(socket, SOL_SOCKET, option, &value, socklen_t(MemoryLayout<Int32>.size))
        }
    }

    extension DispatchIO {
        /// Returns once everything is written, or `false` if that failed.
        fileprivate func write(_ data: Data, on queue: DispatchQueue) async -> Bool {
            await withCheckedContinuation { continuation in
                let bytes = data.withUnsafeBytes { DispatchData(bytes: $0) }
                write(offset: 0, data: bytes, queue: queue) { isDone, _, error in
                    if isDone { continuation.resume(returning: error == 0) }
                }
            }
        }
    }
#endif
