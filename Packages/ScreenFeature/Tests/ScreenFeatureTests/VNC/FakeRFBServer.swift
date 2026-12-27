import Foundation
import Network
import PluggedInCore

@testable import ScreenFeature

/// Listens on loopback, accepts one connection and follows a script.
final class FakeRFBServer: Tunnel {
    typealias Script = @Sendable (Peer) async throws -> Void

    let localPort: NetworkPort
    private let listener: NWListener

    init(_ script: @escaping Script) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Task {
                let peer = Peer(connection)
                do {
                    try await script(peer)
                } catch {}
                connection.cancel()
            }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready:
                    listener?.stateUpdateHandler = nil
                    continuation.resume(returning: listener?.port?.rawValue ?? 0)
                case .failed(let error):
                    listener?.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        guard let port = NetworkPort(Int(port)) else { throw RFBError.disconnected }
        localPort = port
    }

    func close() async { listener.cancel() }

    deinit { listener.cancel() }

    struct Peer: Sendable {
        private let connection: NWConnection

        init(_ connection: NWConnection) {
            self.connection = connection
        }

        func read(_ count: Int) async throws -> [UInt8] {
            try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                    if let data, data.count == count {
                        continuation.resume(returning: Array(data))
                    } else {
                        continuation.resume(throwing: RFBError.disconnected)
                    }
                }
            }
        }

        func write(_ bytes: [UInt8]) async throws {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(
                    content: bytes,
                    contentContext: .defaultMessage,
                    isComplete: false,
                    completion: .contentProcessed { error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    }
                )
            }
        }

        /// Keeps the connection open until the client leaves.
        func waitForClient() async throws {
            while true { _ = try await read(1) }
        }

        /// Exchanges versions and a login without a password, then describes the screen.
        func welcome(width: Int, height: Int, version: String = "003.008") async throws {
            try await write(Array("RFB \(version)\n".utf8))
            _ = try await read(12)
            try await write([1, 1])
            _ = try await read(1)
            try await write(RFBMessage.uint32(0))
            try await describeScreen(width: width, height: height)
            if version == "003.889" { _ = try await read(MacPasteboard.startWatching.count) }
            _ = try await read(RFBMessage.setPixelFormat.count + RFBMessage.setEncodings.count + 10)
        }

        func describeScreen(width: Int, height: Int) async throws {
            _ = try await read(1)
            let name = Array("test".utf8)
            try await write(
                RFBMessage.uint16(width) + RFBMessage.uint16(height) + [UInt8](repeating: 0, count: 16)
                    + RFBMessage.uint32(UInt32(name.count)) + name
            )
        }

        func update(_ rects: [UInt8]...) async throws {
            try await write([0, 0] + RFBMessage.uint16(rects.count) + rects.flatMap(\.self))
        }
    }
}

/// Rectangles as they appear in an update.
enum WireRect {
    static func header(_ x: Int, _ y: Int, _ width: Int, _ height: Int, encoding: Int32) -> [UInt8] {
        [x, y, width, height].flatMap(RFBMessage.uint16) + RFBMessage.uint32(UInt32(bitPattern: encoding))
    }

    static func raw(_ x: Int, _ y: Int, _ width: Int, _ height: Int, pixel: [UInt8]) -> [UInt8] {
        header(x, y, width, height, encoding: 0)
            + Array(repeating: pixel, count: width * height).flatMap(\.self)
    }

    static func zrle(_ x: Int, _ y: Int, _ width: Int, _ height: Int, packed: [UInt8]) -> [UInt8] {
        header(x, y, width, height, encoding: 16) + RFBMessage.uint32(UInt32(packed.count)) + packed
    }
}

extension ScreenFrame {
    /// The pixel as 0xAARRGGBB.
    func pixel(_ x: Int, _ y: Int) -> UInt32 {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        return surface.baseAddress.loadUnaligned(
            fromByteOffset: y * surface.bytesPerRow + x * 4,
            as: UInt32.self
        )
    }
}
