import Accelerate
import IOSurface
import PluggedInCore

/// Copies the computer's picture into the frame that is shown, with the pointer on top.
///
/// RDP sends the pointer apart from the picture, so without this the owner couldn't see it.
struct FrameComposer {
    /// The picture FreeRDP draws into: BGRX, where the fourth byte has no meaning.
    struct Source {
        var pixels: UnsafeRawPointer
        var bytesPerRow: Int
    }

    let frame: ScreenFrame
    private let source: Source
    private var pointer: PointerImage?
    private var pointerPosition = ScreenPoint(x: 0, y: 0)
    /// Where the pointer is drawn now.
    private var drawnPointer: ScreenRect?

    /// - Returns: `nil` if there isn't enough memory for the frame.
    init?(source: Source, size: ScreenSize, inheriting previous: FrameComposer? = nil) {
        guard let frame = ScreenFrame(size: size) else { return nil }
        self.frame = frame
        self.source = source
        pointer = previous?.pointer
        pointerPosition = previous?.pointerPosition ?? pointerPosition
        _ = update([ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: size)])
    }

    /// Takes over new content and returns the parts of the frame that changed.
    mutating func update(_ rects: [ScreenRect]) -> [ScreenRect] {
        let changed = rects.compactMap(clipped)
        guard !changed.isEmpty else { return [] }
        draw {
            for rect in changed { copy(rect) }
            if let drawnPointer, changed.contains(where: { $0.intersection(drawnPointer) != nil }) {
                copy(drawnPointer)
            }
            drawnPointer = blendPointer()
        }
        return changed
    }

    mutating func setPointer(_ image: PointerImage?) -> [ScreenRect] {
        pointer = image
        return redrawPointer()
    }

    mutating func movePointer(to position: ScreenPoint) -> [ScreenRect] {
        guard position != pointerPosition else { return [] }
        pointerPosition = position
        return redrawPointer()
    }

    // MARK: - Drawing

    private mutating func redrawPointer() -> [ScreenRect] {
        let previous = drawnPointer
        draw {
            if let previous { copy(previous) }
            drawnPointer = blendPointer()
        }
        return [previous, drawnPointer].compactMap(\.self)
    }

    private func draw(_ body: () -> Void) {
        frame.surface.lock(options: [], seed: nil)
        body()
        frame.surface.unlock(options: [], seed: nil)
    }

    private func clipped(_ rect: ScreenRect) -> ScreenRect? {
        rect.intersection(ScreenRect(origin: ScreenPoint(x: 0, y: 0), size: frame.size))
    }

    private func destination(_ rect: ScreenRect) -> vImage_Buffer {
        let bytesPerRow = frame.surface.bytesPerRow
        return vImage_Buffer(
            data: frame.surface.baseAddress + rect.origin.y * bytesPerRow + rect.origin.x * 4,
            height: vImagePixelCount(rect.size.height),
            width: vImagePixelCount(rect.size.width),
            rowBytes: bytesPerRow
        )
    }

    private func copy(_ rect: ScreenRect) {
        let offset = rect.origin.y * source.bytesPerRow + rect.origin.x * 4
        var from = vImage_Buffer(
            data: UnsafeMutableRawPointer(mutating: source.pixels + offset),
            height: vImagePixelCount(rect.size.height),
            width: vImagePixelCount(rect.size.width),
            rowBytes: source.bytesPerRow
        )
        var to = destination(rect)
        let alphaChannel: UInt8 = 0x1
        vImageOverwriteChannelsWithScalar_ARGB8888(
            255,
            &from,
            &to,
            alphaChannel,
            vImage_Flags(kvImageDoNotTile)
        )
    }

    private func blendPointer() -> ScreenRect? {
        guard let pointer else { return nil }
        let origin = ScreenPoint(
            x: pointerPosition.x - Int(pointer.hotspot.x),
            y: pointerPosition.y - Int(pointer.hotspot.y)
        )
        let size = ScreenSize(width: Int(pointer.size.width), height: Int(pointer.size.height))
        guard let visible = clipped(ScreenRect(origin: origin, size: size)) else { return nil }
        pointer.pixels.withUnsafeBytes { pixels in
            guard let base = pixels.baseAddress else { return }
            let offset =
                (visible.origin.y - origin.y) * pointer.bytesPerRow + (visible.origin.x - origin.x) * 4
            var top = vImage_Buffer(
                data: UnsafeMutableRawPointer(mutating: base + offset),
                height: vImagePixelCount(visible.size.height),
                width: vImagePixelCount(visible.size.width),
                rowBytes: pointer.bytesPerRow
            )
            var bottom = destination(visible)
            var result = bottom
            vImagePremultipliedAlphaBlend_BGRA8888(&top, &bottom, &result, vImage_Flags(kvImageDoNotTile))
        }
        return visible
    }
}

extension ScreenRect {
    func intersection(_ other: ScreenRect) -> ScreenRect? {
        let left = max(origin.x, other.origin.x)
        let top = max(origin.y, other.origin.y)
        let right = min(origin.x + size.width, other.origin.x + other.size.width)
        let bottom = min(origin.y + size.height, other.origin.y + other.size.height)
        guard left < right, top < bottom else { return nil }
        return ScreenRect(
            origin: ScreenPoint(x: left, y: top),
            size: ScreenSize(width: right - left, height: bottom - top)
        )
    }
}
