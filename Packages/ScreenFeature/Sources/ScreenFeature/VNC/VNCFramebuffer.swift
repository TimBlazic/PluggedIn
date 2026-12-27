import Foundation
import PluggedInCore

/// The surface the engine draws into. It checks every rectangle, because they come from the computer.
struct VNCFramebuffer {
    /// The largest side Metal can show.
    private static let maximumSide = 16_384
    /// Room for two 6K screens side by side, about 160 MB.
    private static let maximumPixels = 42_000_000

    let frame: ScreenFrame

    init(size: ScreenSize) throws(RFBError) {
        guard (1...Self.maximumSide).contains(size.width), (1...Self.maximumSide).contains(size.height),
            size.width * size.height <= Self.maximumPixels,
            let frame = ScreenFrame(size: size)
        else { throw .unsupported }
        self.frame = frame
    }

    var size: ScreenSize { frame.size }

    func contains(_ rect: ScreenRect) -> Bool {
        let (origin, extent) = (rect.origin, rect.size)
        return origin.x >= 0 && origin.y >= 0 && extent.width >= 0 && extent.height >= 0
            && origin.x + extent.width <= size.width && origin.y + extent.height <= size.height
    }

    /// Keeps the surface locked for writing while `body` runs. The canvas must not outlive it.
    func draw<Failure: Error>(_ body: (Canvas) throws(Failure) -> Void) throws(Failure) {
        let surface = frame.surface
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        try body(Canvas(base: surface.baseAddress, bytesPerRow: surface.bytesPerRow, framebuffer: self))
    }

    /// Pixels are 0xFFRRGGBB, which lands in memory as BGRA.
    struct Canvas {
        fileprivate let base: UnsafeMutableRawPointer
        fileprivate let bytesPerRow: Int
        fileprivate let framebuffer: VNCFramebuffer

        func fill(_ rect: ScreenRect, with pixel: UInt32) throws(RFBError) {
            guard framebuffer.contains(rect) else { throw .malformed }
            for row in 0..<rect.size.height {
                line(rect, row).update(repeating: pixel, count: rect.size.width)
            }
        }

        /// - Parameter pixels: At least as many as the rectangle holds, row by row.
        func write(_ pixels: UnsafeBufferPointer<UInt32>, to rect: ScreenRect) throws(RFBError) {
            let (width, height) = (rect.size.width, rect.size.height)
            guard framebuffer.contains(rect), pixels.count >= width * height else { throw .malformed }
            guard let source = pixels.baseAddress else { return }
            for row in 0..<height {
                line(rect, row).update(from: source + row * width, count: width)
            }
        }

        /// Copies pixels within the picture. The two places may overlap.
        func copy(from source: ScreenPoint, to rect: ScreenRect) throws(RFBError) {
            let sourceRect = ScreenRect(origin: source, size: rect.size)
            guard framebuffer.contains(rect), framebuffer.contains(sourceRect) else { throw .malformed }
            let rows = 0..<rect.size.height
            let movesDown = source.y < rect.origin.y
            for offset in rows {
                let row = movesDown ? rows.upperBound - 1 - offset : offset
                memmove(line(rect, row), line(sourceRect, row), rect.size.width * 4)
            }
        }

        /// Reads up to 8 by 8 pixels. Those the rectangle doesn't cover become black.
        func read(_ rect: ScreenRect, into tile: inout [64 of UInt32]) {
            precondition(framebuffer.contains(rect) && rect.size.width <= 8 && rect.size.height <= 8)
            tile = [64 of UInt32](repeating: 0xFF00_0000)
            for row in 0..<rect.size.height {
                let line = line(rect, row)
                for column in 0..<rect.size.width { tile[row * 8 + column] = line[column] }
            }
        }

        /// Writes the part of an 8 by 8 pixel tile that the rectangle covers.
        func write(_ tile: [64 of UInt32], to rect: ScreenRect) {
            precondition(framebuffer.contains(rect) && rect.size.width <= 8 && rect.size.height <= 8)
            for row in 0..<rect.size.height {
                let line = line(rect, row)
                for column in 0..<rect.size.width { line[column] = tile[row * 8 + column] }
            }
        }

        /// - Parameter index: Counted from the upper left corner, row by row.
        func pixel(_ index: Int) -> UInt32? {
            let (y, x) = index.quotientAndRemainder(dividingBy: framebuffer.size.width)
            guard index >= 0, y < framebuffer.size.height else { return nil }
            return (base + y * bytesPerRow + x * 4).load(as: UInt32.self)
        }

        private func line(_ rect: ScreenRect, _ row: Int) -> UnsafeMutablePointer<UInt32> {
            (base + (rect.origin.y + row) * bytesPerRow + rect.origin.x * 4)
                .assumingMemoryBound(to: UInt32.self)
        }
    }
}
