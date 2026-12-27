import PluggedInCore
import Testing

@testable import ScreenFeature

struct ZRLEDecoderTests {
    private let red: [UInt8] = [0, 0, 255]
    private let blue: [UInt8] = [255, 0, 0]

    @Test func decodesEveryKindOfTile() throws {
        let raw = [0] + red + blue + red + blue
        let solid = [1] + blue
        let packed = [2] + red + blue + [0b0100_0000, 0b1000_0000]
        let runs = [128] + red + [2] + blue + [0]
        let paletteRuns = [130] + red + blue + [0x80, 2, 0x01]

        #expect(try pixels(raw) == [.red, .blue, .red, .blue])
        #expect(try pixels(solid) == [.blue, .blue, .blue, .blue])
        #expect(try pixels(packed) == [.red, .blue, .blue, .red])
        #expect(try pixels(runs) == [.red, .red, .red, .blue])
        #expect(try pixels(paletteRuns) == [.red, .red, .red, .blue])
    }

    @Test func splitsLargeRectanglesIntoTiles() throws {
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: 70, height: 65))
        var decoder = try ZRLEDecoder()
        let tiles = [1] + red + [1] + blue + [1] + blue + [1] + red
        let rect = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: framebuffer.size)
        try decoder.decode(#require(ZlibDeflater.flushedStream(tiles)), into: rect, of: framebuffer)

        #expect(framebuffer.frame.pixel(63, 63) == .red)
        #expect(framebuffer.frame.pixel(64, 63) == .blue)
        #expect(framebuffer.frame.pixel(63, 64) == .blue)
        #expect(framebuffer.frame.pixel(69, 64) == .red)
    }

    @Test(
        arguments: [
            [],  // No content at all.
            [0, 1, 2, 3],  // Pixels missing.
            [17],  // A kind that doesn't exist.
            [129],
            [3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 0b1111_0000, 0],  // A color outside the palette.
            [128, 9, 9, 9, 4],  // A run longer than the tile.
            [128, 9, 9, 9, 255, 255, 255, 255],
            [130, 0, 0, 0, 1, 1, 1, 0x7F],
            [1, 9, 9, 9, 1],  // More than one tile's worth.
        ] as [[UInt8]]
    )
    func refusesMalformedTiles(_ tile: [UInt8]) {
        #expect(throws: RFBError.malformed) { try pixels(tile) }
    }

    @Test func refusesDataThatIsNotZlib() throws {
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: 2, height: 2))
        var decoder = try ZRLEDecoder()
        let rect = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: framebuffer.size)
        #expect(throws: RFBError.malformed) {
            try decoder.decode([1, 2, 3, 4, 5, 6], into: rect, of: framebuffer)
        }
    }

    /// More output than fits the decoder's buffer in one step, so tiles straddle its end.
    @Test func readsAcrossItsBuffer() throws {
        let size = ScreenSize(width: 256, height: 256)
        let framebuffer = try VNCFramebuffer(size: size)
        var decoder = try ZRLEDecoder()
        var content: [UInt8] = []
        for tile in 0..<16 {
            content.append(0)
            for index in 0..<(64 * 64) { content += [UInt8(tile), UInt8(index & 0xFF), UInt8(index >> 8)] }
        }
        let rect = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: size)
        try decoder.decode(#require(ZlibDeflater.flushedStream(content)), into: rect, of: framebuffer)
        #expect(framebuffer.frame.pixel(255, 255) == 0xFF0F_FF0F)
        #expect(framebuffer.frame.pixel(64, 1) == 0xFF00_4001)
    }

    /// Any content must either decode or be refused, never trap.
    @Test func survivesRandomContent() throws {
        var random = SeededGenerator(state: 42)
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: 100, height: 70))
        for _ in 0..<2000 {
            let rect = ScreenRect(
                origin: ScreenPoint(x: .random(in: 0...60, using: &random), y: 0),
                size: ScreenSize(
                    width: .random(in: 0...50, using: &random),
                    height: .random(in: 0...80, using: &random)
                )
            )
            let content = (0..<Int.random(in: 1...600, using: &random)).map { _ in
                UInt8.random(in: .min ... .max, using: &random)
            }
            var decoder = try ZRLEDecoder()
            do {
                try decoder.decode(#require(ZlibDeflater.flushedStream(content)), into: rect, of: framebuffer)
            } catch let error as RFBError {
                #expect(error == .malformed)
            }
        }
    }

    /// Decodes a 2 by 2 picture.
    private func pixels(_ tile: [UInt8]) throws -> [UInt32] {
        let size = ScreenSize(width: 2, height: 2)
        let framebuffer = try VNCFramebuffer(size: size)
        var decoder = try ZRLEDecoder()
        let rect = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: size)
        try decoder.decode(#require(ZlibDeflater.flushedStream(tile)), into: rect, of: framebuffer)
        return [(0, 0), (1, 0), (0, 1), (1, 1)].map { framebuffer.frame.pixel($0.0, $0.1) }
    }
}

extension UInt32 {
    static let red: UInt32 = 0xFFFF_0000
    static let blue: UInt32 = 0xFF00_00FF
}

/// The same numbers on every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ state >> 31
    }
}
