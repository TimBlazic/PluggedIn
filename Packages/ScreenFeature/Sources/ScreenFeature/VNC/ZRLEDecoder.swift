import PluggedInCore

/// Decodes ZRLE, a zlib stream of 64 by 64 pixel tiles. It is the encoding Macs prefer.
struct ZRLEDecoder {
    private static let tileSide = 64

    private let inflater: ZlibInflater
    private var tile = [UInt32](repeating: 0, count: tileSide * tileSide)

    init() throws(RFBError) {
        inflater = try ZlibInflater()
    }

    /// The most a rectangle can take when its content doesn't compress at all.
    static func maximumLength(for size: ScreenSize) -> Int {
        let tiles = ((size.width + tileSide - 1) / tileSide) * ((size.height + tileSide - 1) / tileSide)
        let unpacked = size.width * size.height * 4 + tiles * 512
        return unpacked + unpacked / 1000 + 1024
    }

    mutating func decode(
        _ packed: [UInt8],
        into rect: ScreenRect,
        of framebuffer: VNCFramebuffer
    ) throws(RFBError) {
        guard framebuffer.contains(rect) else { throw .malformed }
        inflater.beginMessage(packed)
        try framebuffer.draw { (canvas) throws(RFBError) in
            for y in stride(from: 0, to: rect.size.height, by: Self.tileSide) {
                for x in stride(from: 0, to: rect.size.width, by: Self.tileSide) {
                    let place = ScreenRect(
                        origin: ScreenPoint(x: rect.origin.x + x, y: rect.origin.y + y),
                        size: ScreenSize(
                            width: min(Self.tileSide, rect.size.width - x),
                            height: min(Self.tileSide, rect.size.height - y)
                        )
                    )
                    try decodeTile(place, canvas)
                }
            }
        }
        try inflater.endMessage()
    }

    private mutating func decodeTile(
        _ rect: ScreenRect,
        _ canvas: borrowing VNCFramebuffer.Canvas
    ) throws(RFBError) {
        let kind = try inflater.byte()
        switch kind {
        case 0:
            try readPixels(rect.size.width * rect.size.height)
        case 1:
            return try canvas.fill(rect, with: pixel())
        case 2...16:
            try readPackedPalette(count: Int(kind), size: rect.size)
        case 128:
            try readRuns(count: rect.size.width * rect.size.height)
        case 130...255:
            try readPaletteRuns(colors: Int(kind) - 128, count: rect.size.width * rect.size.height)
        default:
            throw .malformed
        }
        let written = tile.withUnsafeBufferPointer { pixels in
            Result { () throws(RFBError) in try canvas.write(pixels, to: rect) }
        }
        try written.get()
    }

    /// Our pixel format leaves one byte unused, so the computer sends only blue, green and red.
    private func pixel() throws(RFBError) -> UInt32 {
        let blue = UInt32(try inflater.byte())
        let green = UInt32(try inflater.byte())
        let red = UInt32(try inflater.byte())
        return 0xFF00_0000 | red << 16 | green << 8 | blue
    }

    private mutating func readPixels(_ count: Int) throws(RFBError) {
        let bytes = try inflater.bytes(count * 3)
        for index in 0..<count {
            let start = index * 3
            tile[index] =
                0xFF00_0000 | UInt32(bytes[start + 2]) << 16 | UInt32(bytes[start + 1]) << 8
                | UInt32(bytes[start])
        }
    }

    private func palette(_ count: Int) throws(RFBError) -> [UInt32] {
        var colors: [UInt32] = []
        for _ in 0..<count { colors.append(try pixel()) }
        return colors
    }

    private mutating func readPackedPalette(count: Int, size: ScreenSize) throws(RFBError) {
        let colors = try palette(count)
        let bits = count == 2 ? 1 : count <= 4 ? 2 : 4
        let bytesPerRow = (size.width * bits + 7) / 8
        let packed = try inflater.bytes(bytesPerRow * size.height)
        let mask = UInt8(1 << bits - 1)
        for y in 0..<size.height {
            for x in 0..<size.width {
                let bit = x * bits
                let byte = packed[y * bytesPerRow + bit / 8]
                let color = Int(byte >> (8 - bits - bit % 8) & mask)
                guard color < count else { throw .malformed }
                tile[y * size.width + x] = colors[color]
            }
        }
    }

    private mutating func readRuns(count: Int) throws(RFBError) {
        var filled = 0
        while filled < count {
            let color = try pixel()
            try fill(&filled, of: count, with: color, length: runLength(limit: count))
        }
    }

    private mutating func readPaletteRuns(colors colorCount: Int, count: Int) throws(RFBError) {
        let colors = try palette(colorCount)
        var filled = 0
        while filled < count {
            let byte = try inflater.byte()
            let color = Int(byte & 0x7F)
            guard color < colorCount else { throw .malformed }
            let length = byte & 0x80 == 0 ? 1 : try runLength(limit: count)
            try fill(&filled, of: count, with: colors[color], length: length)
        }
    }

    private func runLength(limit: Int) throws(RFBError) -> Int {
        var length = 1
        while true {
            let byte = try inflater.byte()
            length += Int(byte)
            guard length <= limit else { throw .malformed }
            if byte < 255 { return length }
        }
    }

    private mutating func fill(
        _ filled: inout Int,
        of count: Int,
        with color: UInt32,
        length: Int
    ) throws(RFBError) {
        guard filled + length <= count else { throw .malformed }
        for index in filled..<(filled + length) { tile[index] = color }
        filled += length
    }
}
