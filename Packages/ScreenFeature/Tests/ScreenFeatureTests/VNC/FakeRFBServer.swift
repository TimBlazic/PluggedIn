import Foundation
import PluggedInCore

@testable import ScreenFeature

/// A computer that follows a script and then ends the connection.
final class FakeRFBServer: Tunnel {
    typealias Script = @Sendable (Peer) async throws -> Void

    private let tunnel = FakeTunnel()

    init(_ script: @escaping Script) {
        Task { [tunnel] in
            try? await script(Peer(tunnel))
            tunnel.closeOnComputer()
        }
    }

    func receive() async throws -> Data? { try await tunnel.receive() }
    func send(_ data: Data) async throws { try await tunnel.send(data) }
    func close() async { await tunnel.close() }

    actor Peer {
        private let tunnel: FakeTunnel
        private var unread: [UInt8] = []

        init(_ tunnel: FakeTunnel) {
            self.tunnel = tunnel
        }

        func read(_ count: Int) async throws -> [UInt8] {
            while unread.count < count {
                guard let data = await tunnel.receiveOnComputer() else { throw RFBError.disconnected }
                unread += data
            }
            defer { unread.removeFirst(count) }
            return Array(unread.prefix(count))
        }

        func write(_ bytes: [UInt8]) async throws {
            tunnel.sendFromComputer(Data(bytes))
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
            let isMac = version == "003.889"
            if isMac { _ = try await read(MacPasteboard.startWatching.count) }
            let encodings = RFBMessage.setEncodings(withAppleTiles: isMac)
            _ = try await read(RFBMessage.setPixelFormat.count + encodings.count + 10)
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
