import Foundation
import PluggedInCore
import Testing

@testable import ScreenFeature

/// The streams are written by hand from the description of the format, with quantization tables of ones.
struct AppleTileDecoderTests {
    private static let marks = "01101101 01110110 01110011"
    private static let grey: UInt32 = 0xFF7F_7F7F
    /// A tile whose only coefficient is an average of -8.
    private static let greyTile = "0 0 0  00 00  1110 000 0  0 01 0"

    @Test func repeatsCommandsAndClipsAtTheEdges() throws {
        var screen = try Screen(24, 16)
        // Five white tiles and one more.
        try screen.drawFull("000 1 0011  000 0", "", in: rect(0, 0, 20, 12))
        for y in 0..<16 {
            for x in 0..<24 {
                #expect((screen.pixel(x, y) == .max) == (x < 20 && y < 12), "\(x), \(y)")
            }
        }
    }

    @Test func countsLongRepeats() {
        var bits = BitReader(Bits.bytes("0  1 0011  1 1111 00000011  1 1111 10000101 00000010"), from: 0)
        #expect(AppleTileDecoder.repeats(&bits) == 1)
        #expect(AppleTileDecoder.repeats(&bits) == 5)
        #expect(AppleTileDecoder.repeats(&bits) == 3 + 17)
        #expect(AppleTileDecoder.repeats(&bits) == (2 << 7 | 5) + 17)
    }

    @Test func drawsBlackAndWhiteTiles() throws {
        var screen = try Screen(8, 8)
        try screen.drawFull("011 0", "01111111 10000001")
        #expect(
            (0..<8).map { screen.pixel($0, 0) == .max } == [true] + Array(repeating: false, count: 6) + [true]
        )
        #expect((1..<8).allSatisfy { screen.isFilled(0, $0, 8, 1, with: .max) })
    }

    @Test func remembersTheLastColors() throws {
        var screen = try Screen(32, 8)
        let grey = "01001100 100000 100000"
        let red = "01001100 010101 111111"
        let blue = "00011101 111111 011010"
        let halves = String(repeating: "11110000", count: 8)
        try screen.drawFull(
            "100 1 0010",
            "0 0 \(grey)" + "1 0 \(red) \(blue) 00000000 \(halves)" + "0 1" + "1 1 11111111"
        )
        #expect(screen.isFilled(0, 0, 8, 8, with: 0xFF4C_4C4C))
        let redPixel = screen.pixel(8, 0)
        let bluePixel = screen.pixel(12, 0)
        #expect(redPixel >> 16 & 0xFF > 240 && redPixel & 0xFF < 10)
        #expect(bluePixel >> 16 & 0xFF < 10 && bluePixel & 0xFF > 240)
        #expect(screen.isFilled(16, 0, 8, 8, with: 0xFF4C_4C4C))
        #expect(screen.isFilled(24, 0, 8, 8, with: redPixel))
    }

    @Test func copiesTheTilesBeforeAndAbove() throws {
        var screen = try Screen(16, 16)
        let black = String(repeating: "00000000", count: 9)
        try screen.drawFull("000 0  001 0  010 0  011 0", black)
        #expect(screen.isFilled(0, 0, 16, 8, with: .max))
        #expect(screen.isFilled(0, 8, 8, 8, with: .max))
        #expect(screen.isFilled(8, 8, 8, 8, with: 0xFF00_0000))
    }

    @Test func refinesTilesAndDrawsThemAgainByNumber() throws {
        var screen = try Screen(16, 8)
        try screen.drawFull("101 0  000 0", Self.greyTile)
        #expect(screen.isFilled(0, 0, 8, 8, with: Self.grey))

        try screen.decode(
            [1, 14, 19] + Bits.bytes("01 000000  0 1010  0 1010" + Self.marks),
            in: rect(0, 0, 8, 8)
        )
        #expect(screen.isFilled(0, 0, 8, 8, with: Self.grey))
        #expect(screen.isFilled(8, 0, 8, 8, with: .max))

        try screen.drawFull("111 0", "", in: rect(8, 0, 8, 8))
        #expect(screen.isFilled(8, 0, 8, 8, with: Self.grey))
        try screen.drawFull("000 0", "", in: rect(8, 0, 8, 8))
        try screen.drawFull("110 0", "00000000 00000001", in: rect(8, 0, 8, 8))
        #expect(screen.isFilled(8, 0, 8, 8, with: Self.grey))
    }

    /// Packs random tiles the way the format is described, first coarse and then the missing bits.
    @Test(arguments: [(3, 5), (15, 25)], [false, true])
    func restoresTheCoefficientsAfterRefining(precisions: (Int, Int), picksSecond: Bool) throws {
        let transform = try #require(TileTransform(tables: [UInt8](repeating: 1, count: 128)[...]))
        let precision = picksSecond ? precisions.1 : precisions.0
        var random = SeededRandom(state: UInt64(precision))
        for _ in 0..<100 {
            let kept = Int.random(in: 1...64, using: &random)
            var details = (0..<64).map { position in
                guard position < kept, Int.random(in: 0..<3, using: &random) == 0 else { return 0 }
                let limit = position < 6 ? 100 : 40
                return Int.random(in: -limit...limit, using: &random)
            }
            details[0] = Int.random(in: -100...100, using: &random)
            let missing = (0..<64).map {
                $0 < precision ? (precision < 15 ? 3 : 1) : (precision < 15 ? 4 : 3)
            }
            let coarse = (0..<64).map { details[$0] / (1 << missing[$0]) }

            var screen = try Screen(8, 8)
            let head = "0 0 \(picksSecond ? 1 : 0)  00 00" + Packed.number(-details[0])
            try screen.decode(
                Screen.full("101 0", head + Packed.details(coarse), precisions: precisions)
            )
            var block = TileBlock()
            block.luminance[0] = Int16(details[0])
            for position in 1..<64 {
                block.luminance[Zigzag.natural[position]] = Int16(coarse[position] << missing[position])
            }
            #expect(screen.matches(block, transform))

            // Red gets an average of 1 and a first detail of 2, blue stays 0.
            let color = "1 0  01 10  1010" + "0 1010"
            let bits = Packed.refinement(details, coarse, missing, precision: precision)
            try screen.decode([1, 14, 19] + Bits.bytes("01 111111" + bits + color + Self.marks))
            for position in 1..<64 {
                block.luminance[Zigzag.natural[position]] = Int16(details[position])
            }
            block.red[0] = 1
            block.red[1] = 2
            #expect(screen.matches(block, transform))
        }
    }

    @Test func refusesToRefineATileWithoutCoefficients() throws {
        var screen = try Screen(8, 8)
        try screen.drawFull("000 0", "")
        #expect(throws: RFBError.malformed) {
            try screen.decode([1, 14, 19] + Bits.bytes("01 000000  0 1010  0 1010" + Self.marks))
        }
    }

    @Test(
        arguments: [
            [], [7], [2, 1], [0, 3, 5], [0, 3, 5, 0, 0, 200], [0, 3, 5, 0, 0, 6], [1, 14], [1, 14, 19],
        ] as [[UInt8]]
    )
    func refusesBrokenBodies(_ body: [UInt8]) throws {
        var screen = try Screen(8, 8)
        #expect(throws: RFBError.malformed) { try screen.decode(body) }
    }

    @Test func needsTheTablesFirst() throws {
        var decoder = AppleTileDecoder()
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: 8, height: 8))
        #expect(throws: RFBError.malformed) {
            _ = try decoder.decode(Screen.full("000 0", ""), into: rect(0, 0, 8, 8), of: framebuffer)
        }
    }

    /// Whatever arrives, the decoder has to end and stay inside the picture.
    @Test func survivesRandomBodies() throws {
        var random = SeededRandom(state: 7)
        var screen = try Screen(61, 43)
        var drawn = 0
        for _ in 0..<3000 {
            var body = (0..<Int.random(in: 1...400, using: &random)).map { _ in
                UInt8.random(in: 0...255, using: &random)
            }
            body[0] &= 1
            if body.count > 5 { body.replaceSubrange(3...4, with: [0, 0]) }
            let x = Int.random(in: 0..<61, using: &random)
            let y = Int.random(in: 0..<43, using: &random)
            let place = rect(
                x,
                y,
                Int.random(in: 1...(61 - x), using: &random),
                Int.random(in: 1...(43 - y), using: &random)
            )
            if (try? screen.decode(body, in: place)) != nil { drawn += 1 }
        }
        #expect(drawn < 3000)
    }

    @Test func transformsLikeTheExactFormula() throws {
        var random = SeededRandom(state: 3)
        let transform = try #require(TileTransform(tables: [UInt8](repeating: 1, count: 128)[...]))
        for _ in 0..<20 {
            var block = TileBlock()
            for position in 0..<12 {
                block.luminance[Zigzag.natural[position]] = Int16.random(in: -60...60, using: &random)
            }
            var pixels = [64 of UInt32](repeating: 0)
            transform.pixels(of: block, into: &pixels)
            for y in 0..<8 {
                for x in 0..<8 {
                    let expected = min(max(exact(block.luminance, x, y) + 128, 0), 255)
                    #expect(abs(Double(pixels[y * 8 + x] & 0xFF) - expected) <= 1.01)
                }
            }
        }
    }

    private func exact(_ coefficients: [64 of Int16], _ x: Int, _ y: Int) -> Double {
        var sum = 0.0
        for v in 0..<8 {
            for u in 0..<8 where coefficients[v * 8 + u] != 0 {
                let scale = (u == 0 ? 0.5.squareRoot() : 1) * (v == 0 ? 0.5.squareRoot() : 1) / 4
                sum +=
                    scale * Double(coefficients[v * 8 + u]) * cos(Double((2 * x + 1) * u) * .pi / 16)
                    * cos(Double((2 * y + 1) * v) * .pi / 16)
            }
        }
        return sum
    }
}

private func rect(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> ScreenRect {
    ScreenRect(origin: ScreenPoint(x: x, y: y), size: ScreenSize(width: width, height: height))
}

enum Bits {
    /// Packs a string of zeros and ones, and fills the last byte with zeros.
    static func bytes(_ text: String) -> [UInt8] {
        let bits = text.filter { $0 != " " }.map { $0 == "1" ? UInt8(1) : 0 }
        return stride(from: 0, to: bits.count, by: 8).map { start in
            (0..<8).reduce(0) { $0 << 1 | (start + $1 < bits.count ? bits[start + $1] : 0) }
        }
    }
}

private enum Packed {
    static func number(_ value: Int) -> String {
        let magnitude = abs(value)
        let sign = value < 0 ? "1" : "0"
        return switch magnitude {
        case 0: "00"
        case 1: "01" + sign
        case 2...3: "10" + binary(magnitude - 2, 1) + sign
        case 4...7: "110" + binary(magnitude - 4, 2) + sign
        default: ones(magnitude / 8 + 2) + binary(magnitude % 8, 3) + sign
        }
    }

    static func details(_ values: [Int]) -> String {
        var bits = ""
        var position = 1
        while position < 64 {
            guard let next = values[position...].firstIndex(where: { $0 != 0 }) else {
                return bits + "0 01 0"
            }
            bits += zeros(next - position) + detail(values[next], at: next)
            position = next + 1
        }
        return bits
    }

    static func refinement(_ values: [Int], _ coarse: [Int], _ missing: [Int], precision: Int) -> String {
        (1..<64).map { position in
            let value = values[position]
            if coarse[position] != 0 {
                return binary(abs(value) % (1 << missing[position]), missing[position])
            }
            if precision >= 15, position < precision { return value == 0 ? "0" : value < 0 ? "11" : "10" }
            return number(value)
        }.joined()
    }

    private static func detail(_ value: Int, at position: Int) -> String {
        let magnitude = abs(value)
        let sign = value < 0 ? "1" : "0"
        if magnitude == 1 { return "0 1" + sign }
        if position < 6 {
            return magnitude < 18
                ? "1" + ones((magnitude - 2) / 4) + binary((magnitude - 2) % 4, 2) + sign
                : "1" + ones((magnitude - 18) / 8 + 4) + binary((magnitude - 18) % 8, 3) + sign
        }
        return switch magnitude {
        case 2...3: "1" + ones(0) + binary(magnitude - 2, 1) + sign
        case 4...7: "1" + ones(1) + binary(magnitude - 4, 2) + sign
        default: "1" + ones(magnitude / 8 + 1) + binary(magnitude % 8, 3) + sign
        }
    }

    private static func zeros(_ count: Int) -> String {
        switch count {
        case 0...2: return String(repeating: "0 00", count: count)
        case 3...5: return "0 01 1" + binary(count - 3, 2)
        default:
            let rest = count - 6
            return "0 01 1 11" + String(repeating: "111", count: rest / 7) + binary(rest % 7, 3)
        }
    }

    private static func ones(_ count: Int) -> String {
        String(repeating: "1", count: count) + "0"
    }

    private static func binary(_ value: Int, _ count: Int) -> String {
        let digits = String(value, radix: 2)
        return String(repeating: "0", count: count - digits.count) + digits
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ value >> 30) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ value >> 27) &* 0x94D0_49BB_1331_11EB
        return value ^ value >> 31
    }
}

private struct Screen {
    private var decoder = AppleTileDecoder()
    private let framebuffer: VNCFramebuffer

    init(_ width: Int, _ height: Int) throws {
        framebuffer = try VNCFramebuffer(size: ScreenSize(width: width, height: height))
        let tables = [2] + [UInt8](repeating: 1, count: 128)
        #expect(try decoder.decode(tables, into: rect(0, 0, 0, 0), of: framebuffer) == false)
    }

    static func full(_ commands: String, _ data: String, precisions: (Int, Int) = (3, 5)) -> [UInt8] {
        let commands = Bits.bytes("0" + commands + "01101101")
        return [0, UInt8(precisions.0), UInt8(precisions.1), 0, 0, UInt8(6 + commands.count)] + commands
            + Bits.bytes(data + "01101101")
    }

    mutating func drawFull(_ commands: String, _ data: String, in place: ScreenRect? = nil) throws {
        try decode(Self.full(commands, data), in: place)
    }

    mutating func decode(_ body: [UInt8], in place: ScreenRect? = nil) throws {
        let whole = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: framebuffer.size)
        #expect(try decoder.decode(body, into: place ?? whole, of: framebuffer))
    }

    func pixel(_ x: Int, _ y: Int) -> UInt32 {
        framebuffer.frame.pixel(x, y)
    }

    /// Whether the upper left tile looks like these coefficients.
    func matches(_ block: TileBlock, _ transform: TileTransform) -> Bool {
        var expected = [64 of UInt32](repeating: 0)
        transform.pixels(of: block, into: &expected)
        return (0..<64).allSatisfy { pixel($0 % 8, $0 / 8) == expected[$0] }
    }

    func isFilled(_ x: Int, _ y: Int, _ width: Int, _ height: Int, with color: UInt32) -> Bool {
        (y..<y + height).allSatisfy { y in (x..<x + width).allSatisfy { pixel($0, y) == color } }
    }
}
