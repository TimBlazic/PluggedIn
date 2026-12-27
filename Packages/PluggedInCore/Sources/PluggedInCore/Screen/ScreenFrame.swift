import IOSurface

/// The computer's screen as a 32-bit BGRA surface, which Metal and Core Animation can show without a copy.
///
/// An engine keeps drawing into the same surface until the size changes, so hold the surface's read lock
/// while reading its memory.
public struct ScreenFrame: @unchecked Sendable {
    public let surface: IOSurface

    public var size: ScreenSize { ScreenSize(width: surface.width, height: surface.height) }

    public init(surface: IOSurface) {
        self.surface = surface
    }

    public init?(size: ScreenSize) {
        let bytesPerPixel = 4
        guard size.width > 0, size.height > 0,
            let surface = IOSurface(properties: [
                .width: size.width,
                .height: size.height,
                .bytesPerElement: bytesPerPixel,
                .pixelFormat: 0x4247_5241,  // 'BGRA'
            ])
        else { return nil }
        self.surface = surface
    }
}

/// In the computer's own pixels.
public struct ScreenSize: Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// In the computer's own pixels, from the top left corner.
public struct ScreenPoint: Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public struct ScreenRect: Hashable, Sendable {
    public var origin: ScreenPoint
    public var size: ScreenSize

    public init(origin: ScreenPoint, size: ScreenSize) {
        self.origin = origin
        self.size = size
    }
}
