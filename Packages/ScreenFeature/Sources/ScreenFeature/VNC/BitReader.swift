/// Reads bits, the most significant one of each byte first. Past the end it reads zeros.
struct BitReader {
    /// How far past the end is still fine, because the last tile can end in the last byte.
    private static let allowedExcess = 500

    private let bytes: [UInt8]
    private var next: Int
    private var window: UInt64 = 0
    private var held = 0

    init(_ bytes: [UInt8], from start: Int) {
        self.bytes = bytes
        next = start
    }

    var isPastEnd: Bool { next > bytes.count + Self.allowedExcess }

    /// - Parameter count: At most 24.
    mutating func bits(_ count: Int) -> Int {
        while held < count {
            window = window << 8 | (next < bytes.count ? UInt64(bytes[next]) : 0)
            next += 1
            held += 8
        }
        held -= count
        return Int(truncatingIfNeeded: window >> UInt64(held)) & (1 << count - 1)
    }

    mutating func bit() -> Bool {
        bits(1) == 1
    }

    /// Counts the ones before the next zero and skips both. `nil` stands for `limit` ones or more.
    mutating func ones(below limit: Int) -> Int? {
        var count = 0
        while bit() {
            count += 1
            if count == limit { return nil }
        }
        return count
    }
}
