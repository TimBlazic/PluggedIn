import Foundation
import Network
import PluggedInCore
import Synchronization

/// The TCP connection to the tunnel's local end.
final class RFBConnection: Sendable {
    private let connection: NWConnection
    private let opening = Mutex<CheckedContinuation<Void, any Error>?>(nil)

    init(port: NetworkPort) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.requiredInterfaceType = .loopback
        parameters.preferNoProxies = true
        connection = NWConnection(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(integerLiteral: port.rawValue),
            using: parameters
        )
    }

    func open() async throws {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.finishOpening(.success(()))
            // Nothing listens there, and waiting won't change that.
            case .waiting, .failed: self?.cancel()
            case .cancelled: self?.finishOpening(.failure(RFBError.disconnected))
            default: break
            }
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                opening.withLock { $0 = continuation }
                connection.start(queue: .global(qos: .userInitiated))
            }
        } onCancel: {
            cancel()
        }
    }

    /// Returns between 1 and `limit` bytes.
    func receive(atMost limit: Int) async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: limit) { data, _, _, _ in
                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: RFBError.disconnected)
                    }
                }
            }
        } onCancel: {
            cancel()
        }
    }

    /// Sends one or more whole messages. Messages from different callers don't mix.
    func send(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(
                content: bytes,
                completion: .contentProcessed { error in
                    if error == nil {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: RFBError.disconnected)
                    }
                }
            )
        }
    }

    func cancel() {
        connection.cancel()
    }

    private func finishOpening(_ result: Result<Void, any Error>) {
        let continuation = opening.withLock { opening in
            defer { opening = nil }
            return opening
        }
        continuation?.resume(with: result)
    }
}
