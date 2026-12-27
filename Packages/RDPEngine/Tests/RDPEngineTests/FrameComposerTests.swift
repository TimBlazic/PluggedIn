import CoreGraphics
import PluggedInCore
import Testing

@testable import RDPEngine

struct FrameComposerTests {
    private let size = ScreenSize(width: 40, height: 30)
    private let whole = ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: ScreenSize(width: 40, height: 30))

    /// Runs `body` with a computer's picture whose pixels are all `0x00AABBCC`.
    private func withPicture(
        _ body: (UnsafeMutableBufferPointer<UInt32>, inout FrameComposer) throws -> Void
    ) throws {
        let pixels = UnsafeMutableBufferPointer<UInt32>.allocate(capacity: 40 * 30)
        defer { pixels.deallocate() }
        pixels.initialize(repeating: 0x00AA_BBCC)
        let base = try #require(UnsafeRawPointer(pixels.baseAddress))
        var composer = try #require(FrameComposer(source: .init(pixels: base, bytesPerRow: 160), size: size))
        try body(pixels, &composer)
    }

    private func pixel(_ x: Int, _ y: Int, in frame: ScreenFrame) -> UInt32 {
        frame.surface.lock(options: .readOnly, seed: nil)
        defer { frame.surface.unlock(options: .readOnly, seed: nil) }
        return frame.surface.baseAddress.load(
            fromByteOffset: y * frame.surface.bytesPerRow + x * 4,
            as: UInt32.self
        )
    }

    private let redDot = PointerImage(
        width: 2,
        height: 2,
        hotspot: CGPoint(x: 1, y: 1),
        pixels: Array(repeating: [0, 0, 255, 255], count: 4).flatMap(\.self)
    )

    @Test func startsWithThePictureAndSolidAlpha() throws {
        try withPicture { _, composer in
            #expect(pixel(0, 0, in: composer.frame) == 0xFFAA_BBCC)
            #expect(pixel(39, 29, in: composer.frame) == 0xFFAA_BBCC)
        }
    }

    @Test func copiesOnlyWhatChanged() throws {
        try withPicture { pixels, composer in
            pixels.update(repeating: 0x0011_2233)
            let rect = ScreenRect(origin: ScreenPoint(x: 5, y: 5), size: ScreenSize(width: 2, height: 2))
            #expect(composer.update([rect]) == [rect])
            #expect(pixel(5, 5, in: composer.frame) == 0xFF11_2233)
            #expect(pixel(7, 5, in: composer.frame) == 0xFFAA_BBCC)
        }
    }

    @Test func keepsRectanglesInsideTheFrame() throws {
        try withPicture { _, composer in
            let outside = ScreenRect(
                origin: ScreenPoint(x: 35, y: -5),
                size: ScreenSize(width: 100, height: 10)
            )
            #expect(
                composer.update([outside]) == [
                    ScreenRect(origin: ScreenPoint(x: 35, y: 0), size: ScreenSize(width: 5, height: 5))
                ]
            )
            let beyond = ScreenRect(origin: ScreenPoint(x: 90, y: 90), size: ScreenSize(width: 1, height: 1))
            #expect(composer.update([beyond]).isEmpty)
        }
    }

    @Test func drawsMovesAndHidesThePointer() throws {
        try withPicture { _, composer in
            _ = composer.movePointer(to: ScreenPoint(x: 10, y: 10))
            #expect(composer.setPointer(redDot).count == 1)
            #expect(pixel(9, 9, in: composer.frame) == 0xFFFF_0000)

            #expect(composer.movePointer(to: ScreenPoint(x: 20, y: 10)).count == 2)
            #expect(pixel(9, 9, in: composer.frame) == 0xFFAA_BBCC)
            #expect(pixel(20, 10, in: composer.frame) == 0xFFFF_0000)

            #expect(composer.setPointer(nil).count == 1)
            #expect(pixel(20, 10, in: composer.frame) == 0xFFAA_BBCC)
        }
    }

    @Test func keepsThePointerOnTopOfNewContent() throws {
        try withPicture { _, composer in
            _ = composer.movePointer(to: ScreenPoint(x: 10, y: 10))
            _ = composer.setPointer(redDot)
            _ = composer.update([whole])
            #expect(pixel(10, 10, in: composer.frame) == 0xFFFF_0000)
        }
    }

    @Test func clipsThePointerAtTheEdges() throws {
        try withPicture { _, composer in
            _ = composer.setPointer(redDot)
            #expect(pixel(0, 0, in: composer.frame) == 0xFFFF_0000)
            #expect(pixel(1, 1, in: composer.frame) == 0xFFAA_BBCC)
            _ = composer.movePointer(to: ScreenPoint(x: 500, y: 500))
            #expect(pixel(0, 0, in: composer.frame) == 0xFFAA_BBCC)
        }
    }

    @Test func blendsTranslucentPointers() throws {
        let half = PointerImage(straightAlphaPixels: [0, 0, 255, 128], width: 1, height: 1, hotspot: .zero)
        #expect(half.pixels == [0, 0, 128, 128])
    }

    @Test func hasAnArrow() {
        let opaque = stride(from: 3, to: PointerImage.arrow.pixels.count, by: 4)
            .filter { PointerImage.arrow.pixels[$0] == 255 }
        #expect(opaque.count > 40)
    }
}
