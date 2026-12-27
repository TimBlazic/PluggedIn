import CoreGraphics
import Metal
import PluggedInCore
import Testing

@testable import ScreenFeature

struct FrameRendererTests {
    /// Some widths need padding at the end of each row, which Metal and the surface have to agree on.
    @Test(arguments: [1366, 1280, 333])
    func drawsThePictureInPlace(width: Int) throws {
        let height = width * 3 / 5
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: width, height: height))
        // One stripe in the middle, so that a picture drawn in the wrong place misses it.
        let stripe = ScreenRect(
            origin: ScreenPoint(x: 0, y: height * 2 / 5),
            size: ScreenSize(width: width, height: height / 5)
        )
        try framebuffer.draw { (canvas) throws(RFBError) in
            try canvas.fill(ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: framebuffer.size), with: .blue)
            try canvas.fill(stripe, with: .red)
        }

        // The picture covers the rows from 20 to 80, and the stripe those from 44 to 56.
        let pixels = try render(framebuffer.frame, picture: CGRect(x: 0, y: 20, width: 100, height: 60))
        for x in [2, 50, 97] {
            let column = [16, 25, 40, 47, 53, 60, 75, 84].map { closestColor(to: pixels[$0 * 100 + x]) }
            #expect(column == [.black, .blue, .blue, .red, .red, .blue, .blue, .black])
        }
    }

    @Test func drawsOnlyThePartInViewWhenZoomed() throws {
        let framebuffer = try VNCFramebuffer(size: ScreenSize(width: 100, height: 100))
        let corner = ScreenRect(origin: ScreenPoint(x: 90, y: 90), size: ScreenSize(width: 10, height: 10))
        try framebuffer.draw { (canvas) throws(RFBError) in try canvas.fill(corner, with: .red) }

        // Ten times larger and moved so that the red corner starts at 50, 50.
        let pixels = try render(
            framebuffer.frame,
            picture: CGRect(x: -850, y: -850, width: 1000, height: 1000)
        )
        #expect(pixels[70 * 100 + 70] == .red)
        #expect(pixels[30 * 100 + 30] != .red)
        #expect(pixels[70 * 100 + 30] != .red)
    }

    /// The scaling filter is off by a few levels, mostly near edges.
    private func closestColor(to pixel: UInt32) -> UInt32? {
        [UInt32.black, .red, .blue].first { color in
            [0, 8, 16].allSatisfy { shift in
                abs(Int(pixel >> shift & 0xFF) - Int(color >> shift & 0xFF)) <= 8
            }
        }
    }

    /// Draws into a target of 100 by 100 pixels.
    private func render(_ frame: ScreenFrame, picture: CGRect) throws -> [UInt32] {
        let renderer = try #require(FrameRenderer())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 100,
            height: 100,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
        let commands = try #require(renderer.draw(frame, to: target, picture: picture))
        commands.commit()
        commands.waitUntilCompleted()
        #expect(commands.status == .completed)

        var pixels = [UInt32](repeating: 0, count: 100 * 100)
        target.getBytes(
            &pixels,
            bytesPerRow: 400,
            from: MTLRegionMake2D(0, 0, 100, 100),
            mipmapLevel: 0
        )
        return pixels
    }
}

extension UInt32 {
    fileprivate static let black: UInt32 = 0xFF00_0000
}
