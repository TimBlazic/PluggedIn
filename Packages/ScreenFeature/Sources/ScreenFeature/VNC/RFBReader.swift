/// Cuts the incoming bytes into the pieces the protocol asks for.
final class RFBReader {
    private static let chunkSize = 256 * 1024

    private let connection: RFBConnection
    private var buffer: [UInt8] = []
    private var position = 0

    init(connection: RFBConnection) {
        self.connection = connection
    }

    /// Memory grows with what actually arrives, not with the length the computer announced.
    nonisolated(nonsending) func bytes(_ count: Int) async throws -> [UInt8] {
        var result: [UInt8] = []
        while result.count < count {
            if position == buffer.count { try await refill() }
            let end = min(buffer.count, position + count - result.count)
            result += buffer[position..<end]
            position = end
        }
        return result
    }

    nonisolated(nonsending) func skip(_ count: Int) async throws {
        var remaining = count
        while remaining > 0 {
            if position == buffer.count { try await refill() }
            let step = min(buffer.count - position, remaining)
            position += step
            remaining -= step
        }
    }

    nonisolated(nonsending) func uint8() async throws -> UInt8 {
        if position == buffer.count { try await refill() }
        defer { position += 1 }
        return buffer[position]
    }

    nonisolated(nonsending) func uint16() async throws -> Int {
        try await bytes(2).reduce(0) { $0 << 8 | Int($1) }
    }

    nonisolated(nonsending) func uint32() async throws -> UInt32 {
        try await bytes(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    private nonisolated(nonsending) func refill() async throws {
        buffer = Array(try await connection.receive(atMost: Self.chunkSize))
        position = 0
    }
}
