import Foundation
import PluggedInCore

/// The tunnel as the VNC client sees it, where every failure means the same.
final class RFBConnection: Sendable {
    private let tunnel: any Tunnel

    init(tunnel: any Tunnel) {
        self.tunnel = tunnel
    }

    /// Returns at least one byte.
    func receive() async throws -> Data {
        while let data = try? await tunnel.receive() {
            if !data.isEmpty { return data }
        }
        throw RFBError.disconnected
    }

    /// Sends one or more whole messages. Messages from different callers don't mix.
    func send(_ bytes: [UInt8]) async throws {
        do {
            try await tunnel.send(Data(bytes))
        } catch {
            throw RFBError.disconnected
        }
    }

    func cancel() {
        Task { [tunnel] in await tunnel.close() }
    }
}
