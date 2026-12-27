#if FREERDP
    import Foundation
    import Network
    import PluggedInCore
    import Synchronization

    /// Accepts connections on this device and gives each the same answer to its first message.
    final class LoopbackServer: Tunnel {
        let localPort: NetworkPort
        private let listener: NWListener
        private let connections: Connections

        /// Keeps the connections open, because `NWConnection` closes when it is released.
        private final class Connections: Sendable {
            let all = Mutex<[NWConnection]>([])
        }

        init(answer: [UInt8]?) async throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let listener = try NWListener(using: parameters)
            let queue = DispatchQueue(label: "LoopbackServer")
            let connections = Connections()
            listener.newConnectionHandler = { connection in
                connections.all.withLock { $0.append(connection) }
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                    guard let answer else { return }
                    connection.send(content: Data(answer), completion: .idempotent)
                }
            }
            let port = await withCheckedContinuation { (ready: CheckedContinuation<UInt16?, Never>) in
                listener.stateUpdateHandler = { [weak listener] state in
                    switch state {
                    case .ready:
                        ready.resume(returning: listener?.port?.rawValue)
                        listener?.stateUpdateHandler = nil
                    case .failed, .cancelled:
                        ready.resume(returning: nil)
                        listener?.stateUpdateHandler = nil
                    default: break
                    }
                }
                listener.start(queue: queue)
            }
            guard let port, let localPort = NetworkPort(Int(port)) else { throw CocoaError(.fileReadUnknown) }
            self.listener = listener
            self.connections = connections
            self.localPort = localPort
        }

        func close() async {
            listener.cancel()
            connections.all.withLock { all in
                for connection in all { connection.cancel() }
                all = []
            }
        }
    }
#endif
