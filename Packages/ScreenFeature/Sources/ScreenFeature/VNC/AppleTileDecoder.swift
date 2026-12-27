import PluggedInCore

/// Decodes the 8 by 8 pixel tiles that Macs send to Apple's own Screen Sharing (encoding 0x3F3).
///
/// They take a small part of what ZRLE does, because photos and shadows are packed much like JPEG. While the
/// picture changes, the Mac sends a coarse version, and then refines it.
///
/// Apple doesn't document the format. This follows the description and the decoder of the remotex project
/// (MIT, see Licenses), including what Apple's viewer does with odd input, because the Mac counts on it.
struct AppleTileDecoder {
    private enum Kind {
        static let full: UInt8 = 0
        static let refinement: UInt8 = 1
        static let tables: UInt8 = 2
    }

    /// What the Mac still knows about a tile it has sent.
    private struct Tile {
        var precision = 0
        /// In zigzag order, the average first.
        var luminance = [64 of Int8](repeating: 0)
        /// Only the averages. Tiles that never had coefficients have none.
        var averages: (red: Int8, blue: Int8)?
        /// The last full update that drew the tile.
        var update: UInt32 = 0
        var copy: (tile: Int, pixel: Int)?
    }

    /// A refined tile, in zigzag order. The Mac can ask for it again by its number.
    private struct Refined {
        static let redCount = 15
        static let blueCount = 20

        var luminance = [64 of Int8](repeating: 0)
        var red = [15 of Int8](repeating: 0)
        var blue = [20 of Int8](repeating: 0)
    }

    private static let mark = 0x6D
    private static let refinementMarks = [0x6D, 0x76, 0x73]
    private static let lastCachedNumber = 64_999
    private static let white: UInt32 = 0xFFFF_FFFF
    private static let black: UInt32 = 0xFF00_0000

    private var tiles: [Tile] = []
    private var size = ScreenSize(width: 0, height: 0)
    private var transform: TileTransform?
    private var updates: UInt32 = 0

    private var cache: [Refined] = []
    private var cachedCount = 0
    private var lastWritten = 0
    private var lastDrawn = 0

    private var pixels = [64 of UInt32](repeating: 0)

    private var tilesAcross: Int { (size.width + 7) / 8 }

    /// Generous, because even tiles that don't compress take less than the pixels themselves.
    static func maximumLength(for size: ScreenSize) -> Int {
        size.width * size.height * 4 + 64 * 1024
    }

    /// - Returns: Whether something was drawn.
    mutating func decode(
        _ body: [UInt8],
        into rect: ScreenRect,
        of framebuffer: VNCFramebuffer
    ) throws(RFBError) -> Bool {
        guard let kind = body.first else { throw .malformed }
        if kind == Kind.tables {
            guard let transform = TileTransform(tables: body.dropFirst()) else { throw .malformed }
            self.transform = transform
            return false
        }

        guard let transform, framebuffer.contains(rect), rect.size.width > 0, rect.size.height > 0
        else { throw .malformed }
        if framebuffer.size != size {
            size = framebuffer.size
            tiles = Array(repeating: Tile(), count: tilesAcross * ((size.height + 7) / 8))
        }
        try framebuffer.draw { (canvas) throws(RFBError) in
            switch kind {
            case Kind.full: try drawFull(body, Scan(rect, tilesAcross: tilesAcross), transform, canvas)
            case Kind.refinement: try refine(body, Scan(rect, tilesAcross: tilesAcross), transform, canvas)
            default: throw .malformed
            }
        }
        return true
    }

    // MARK: - Full updates

    private mutating func drawFull(
        _ body: [UInt8],
        _ start: Scan,
        _ transform: TileTransform,
        _ canvas: VNCFramebuffer.Canvas
    ) throws(RFBError) {
        guard body.count >= 6 else { throw .malformed }
        let precisions = (coarse: Int(body[1]), fine: Int(body[2]))
        let dataStart = Int(body[3]) << 16 | Int(body[4]) << 8 | Int(body[5])
        guard dataStart <= body.count else { throw .malformed }
        var commands = BitReader(body, from: 6)
        var data = BitReader(body, from: dataStart)
        _ = commands.bit()
        updates &+= 1

        var scan = start
        var single = Self.black
        var pair: (UInt32, UInt32) = (Self.white, 0xFFFE_D5B5)
        var previous = TileBlock()
        var lastCoded: Int?
        var before = scan.pixel(in: size)
        while true {
            guard !commands.isPastEnd, !data.isPastEnd else { throw .malformed }
            let command = commands.bits(3)
            for _ in 0..<Self.repeats(&commands) {
                let index = scan.index
                let here = scan.pixel(in: size)
                guard tiles.indices.contains(index) else { throw .malformed }
                tiles[index].update = updates
                tiles[index].copy = nil

                switch command {
                case 0:
                    pixels = [64 of UInt32](repeating: Self.white)
                case 1:
                    if index > 0 { tiles[index].copy = (index - 1, before) }
                    canvas.read(scan.place, into: &pixels)
                    copyPixels(from: before, canvas)
                case 2:
                    let above = here - 8 * size.width
                    if index >= tilesAcross {
                        tiles[index].copy = (index - tilesAcross, max(0, above))
                    }
                    canvas.read(scan.place, into: &pixels)
                    copyPixels(from: above, canvas)
                case 3:
                    readMask(&data, set: Self.white, clear: Self.black)
                case 4:
                    let hasTwoColors = data.bit()
                    let reusesColors = data.bit()
                    if hasTwoColors {
                        if !reusesColors { pair = (Self.color(&data), Self.color(&data)) }
                        readMask(&data, set: pair.0, clear: pair.1)
                    } else {
                        if !reusesColors { single = Self.color(&data) }
                        pixels = [64 of UInt32](repeating: single)
                    }
                case 5:
                    try readBlock(&data, &previous, precisions, tile: index, lastCoded: lastCoded)
                    lastCoded = index
                    transform.pixels(of: previous, into: &pixels)
                default:
                    canvas.read(scan.place, into: &pixels)
                    readCached(command == 6 ? data.bits(16) : lastDrawn + 1, transform)
                }
                canvas.write(pixels, to: scan.place)

                before = here
                guard scan.advance() else {
                    guard commands.bits(8) == Self.mark, data.bits(8) == Self.mark else { throw .malformed }
                    return
                }
            }
        }
    }

    /// How many tiles a command covers.
    static func repeats(_ bits: inout BitReader) -> Int {
        guard bits.bit() else { return 1 }
        let short = bits.bits(4)
        guard short == 15 else { return short + 2 }
        let first = bits.bits(8)
        guard first >= 0x80 else { return first + 17 }
        let second = bits.bits(8)
        guard second >= 0x80 else { return (second << 7 | first & 0x7F) + 17 }
        return (bits.bits(8) << 14 | (second & 0x7F) << 7 | first & 0x7F) + 17
    }

    private static func color(_ data: inout BitReader) -> UInt32 {
        let y = data.bits(8)
        let cb = data.bits(6) << 2
        let cr = data.bits(6) << 2
        return TileTransform.color(y: y, cb: cb, cr: cr)
    }

    /// Rows that are all `set` take one bit, the others one bit per pixel.
    private mutating func readMask(_ data: inout BitReader, set: UInt32, clear: UInt32) {
        let rows = data.bits(8)
        for row in 0..<8 {
            let mask = rows & (0x80 >> row) != 0 ? 0xFF : data.bits(8)
            for column in 0..<8 {
                pixels[row * 8 + column] = mask & (0x80 >> column) != 0 ? set : clear
            }
        }
    }

    /// The Mac addresses pixels as one long row, so a tile can continue at the start of the next line.
    private mutating func copyPixels(from start: Int, _ canvas: VNCFramebuffer.Canvas) {
        for row in 0..<8 {
            let first = start + row * size.width
            guard first >= 0 else { continue }
            for column in 0..<8 {
                guard let pixel = canvas.pixel(first + column) else { return }
                pixels[row * 8 + column] = pixel
            }
        }
    }

    /// Most numbers are the difference to the tile before.
    private mutating func readBlock(
        _ data: inout BitReader,
        _ block: inout TileBlock,
        _ precisions: (coarse: Int, fine: Int),
        tile index: Int,
        lastCoded: Int?
    ) throws(RFBError) {
        if data.bit() {
            guard let lastCoded else {
                block = TileBlock()
                return
            }
            tiles[index].precision = tiles[lastCoded].precision
            tiles[index].luminance = tiles[lastCoded].luminance
            tiles[index].averages = tiles[lastCoded].averages
            return
        }

        let keepsColor = data.bit()
        let precision = data.bit() ? precisions.fine : precisions.coarse
        if !keepsColor {
            block.blue[0] = (block.blue[0] / 2 &- (try Self.number(&data))) &* 2
            block.red[0] = (block.red[0] / 2 &- (try Self.number(&data))) &* 2
        }
        let average = block.luminance[0] &- (try Self.number(&data))
        block.luminance = [64 of Int16](repeating: 0)
        block.luminance[0] = average
        guard try readDetails(&data, &block.luminance, precision: precision) else { return }

        tiles[index].precision = precision
        for position in 0..<64 {
            tiles[index].luminance[position] =
                Int8(truncatingIfNeeded: block.luminance[Zigzag.natural[position]])
        }
        tiles[index].averages = (
            Int8(truncatingIfNeeded: block.red[0]), Int8(truncatingIfNeeded: block.blue[0])
        )
    }

    /// - Returns: `false` when the tile is cut short and can't be refined.
    private func readDetails(
        _ data: inout BitReader,
        _ luminance: inout [64 of Int16],
        precision: Int
    ) throws(RFBError) -> Bool {
        var position = 1
        while position < 64 {
            // The lowest bits are left for the refinement.
            let shift = position < precision ? (precision < 15 ? 3 : 1) : (precision < 15 ? 4 : 3)
            if data.bit() {
                let isEarly = position < 6
                guard let ones = data.ones(below: isEarly ? 33 : 19) else {
                    if isEarly { throw .malformed }
                    return false
                }
                let magnitude =
                    switch (isEarly, ones) {
                    case (true, ..<4): 2 + 4 * ones + data.bits(2)
                    case (true, _): 18 + 8 * (ones - 4) + data.bits(3)
                    case (false, 0): 2 + data.bits(1)
                    case (false, 1): 4 + data.bits(2)
                    case (false, _): 8 * (ones - 1) + data.bits(3)
                    }
                let value = data.bit() ? -magnitude : magnitude
                luminance[Zigzag.natural[position]] = Int16(truncatingIfNeeded: value << shift)
                position += 1
                continue
            }
            switch data.bits(2) {
            case 0b00:
                position += 1
            case 0b10:
                luminance[Zigzag.natural[position]] = 1 << shift
                position += 1
            case 0b11:
                luminance[Zigzag.natural[position]] = -(1 << shift)
                position += 1
            default:
                guard data.bit() else { return true }
                let short = data.bits(2)
                var run = short + 3
                if short == 3 {
                    var more = 7
                    while more == 7, position + run < 64 {
                        more = data.bits(3)
                        run += more
                    }
                    guard position + run < 64 else { throw .malformed }
                }
                position += run
            }
        }
        return true
    }

    private static func number(_ bits: inout BitReader) throws(RFBError) -> Int16 {
        guard let ones = bits.ones(below: 39) else { throw .malformed }
        let magnitude: Int
        switch ones {
        case 0:
            guard bits.bit() else { return 0 }
            magnitude = 1
        case 1: magnitude = 2 + bits.bits(1)
        case 2: magnitude = 4 + bits.bits(2)
        default: magnitude = 8 * (ones - 2) + bits.bits(3)
        }
        return Int16(bits.bit() ? -magnitude : magnitude)
    }

    // MARK: - Refinements

    private mutating func refine(
        _ body: [UInt8],
        _ start: Scan,
        _ transform: TileTransform,
        _ canvas: VNCFramebuffer.Canvas
    ) throws(RFBError) {
        guard body.count >= 3 else { throw .malformed }
        let counts = (red: min(Int(body[1]), 64), blue: min(Int(body[2]), 64))
        var bits = BitReader(body, from: 3)
        var scan = start
        while true {
            guard tiles.indices.contains(scan.index) else { throw .malformed }
            let command = bits.bits(2)
            if command != 0 {
                canvas.read(scan.place, into: &pixels)
                switch command {
                case 1:
                    let block = try readRefinement(&bits, of: tiles[scan.index], counts)
                    transform.pixels(of: block, into: &pixels)
                case 2:
                    let tile = tiles[scan.index]
                    if let copy = tile.copy, tiles[copy.tile].update == tile.update {
                        copyPixels(from: copy.pixel, canvas)
                    }
                default:
                    readCached(bits.bit() ? lastDrawn + 1 : bits.bits(16), transform)
                }
                canvas.write(pixels, to: scan.place)
            }
            guard scan.advance() else { break }
            guard !bits.isPastEnd else { throw .malformed }
        }
        for mark in Self.refinementMarks {
            guard bits.bits(8) == mark else { throw .malformed }
        }
    }

    /// Reads the bits the full update left out, and the colors as JPEG packs them.
    private mutating func readRefinement(
        _ bits: inout BitReader,
        of tile: Tile,
        _ counts: (red: Int, blue: Int)
    ) throws(RFBError) -> TileBlock {
        guard let averages = tile.averages else { throw .malformed }
        let isCoarse = tile.precision < 15
        let count = bits.bits(6) + 1
        var refined = Refined()
        var block = TileBlock()
        refined.luminance[0] = tile.luminance[0]
        for position in 1..<64 where position < count {
            let known = tile.luminance[position]
            let isBelow = position < tile.precision
            if known != 0 {
                let missing = isBelow ? (isCoarse ? 3 : 1) : (isCoarse ? 4 : 3)
                let more = Int8(bits.bits(missing))
                refined.luminance[position] = known < 0 ? known &- more : known &+ more
            } else if isBelow, !isCoarse {
                if bits.bit() { refined.luminance[position] = bits.bit() ? -1 : 1 }
            } else {
                refined.luminance[position] = Int8(truncatingIfNeeded: try Self.number(&bits))
            }
        }
        for position in 0..<64 {
            block.luminance[Zigzag.natural[position]] = Int16(refined.luminance[position])
        }

        block.red = Self.readColor(&bits, average: averages.red, count: counts.red)
        block.blue = Self.readColor(&bits, average: averages.blue, count: counts.blue)
        for position in 0..<Refined.redCount {
            refined.red[position] = Int8(truncatingIfNeeded: block.red[Zigzag.natural[position]])
        }
        for position in 0..<Refined.blueCount {
            refined.blue[position] = Int8(truncatingIfNeeded: block.blue[Zigzag.natural[position]])
        }
        remember(refined)
        return block
    }

    private static func readColor(_ bits: inout BitReader, average: Int8, count: Int) -> [64 of Int16] {
        var block = [64 of Int16](repeating: 0)
        var refined = average
        if bits.bit() {
            let isNegative = average == 0 ? bits.bit() : average < 0
            refined = isNegative ? average &- 1 : average &+ 1
        }
        block[0] = Int16(refined)

        var position = 0
        while position < count {
            let symbol = Int(JPEGHuffman.symbol(&bits))
            let (run, length) = (symbol >> 4, symbol & 15)
            if length == 0 {
                guard run == 15 else { break }
                position += 15
            } else {
                position += run
                let value = bits.bits(length)
                let isNegative = value < 1 << (length - 1)
                block[Zigzag.natural[position + 1]] = Int16(isNegative ? value + 1 - 1 << length : value)
            }
            position += 1
        }
        return block
    }

    // MARK: - Tiles by number

    private mutating func remember(_ refined: Refined) {
        if cache.isEmpty { cache = Array(repeating: Refined(), count: Self.lastCachedNumber + 1) }
        lastWritten = lastWritten == Self.lastCachedNumber ? 1 : lastWritten + 1
        cachedCount = max(cachedCount, lastWritten)
        cache[lastWritten] = refined
    }

    /// Leaves the pixels alone if there is no such tile.
    private mutating func readCached(_ number: Int, _ transform: TileTransform) {
        guard number > 0, number <= cachedCount else { return }
        let refined = cache[number]
        var block = TileBlock()
        for position in 0..<64 {
            block.luminance[Zigzag.natural[position]] = Int16(refined.luminance[position])
        }
        for position in 0..<Refined.redCount {
            block.red[Zigzag.natural[position]] = Int16(refined.red[position])
        }
        for position in 0..<Refined.blueCount {
            block.blue[Zigzag.natural[position]] = Int16(refined.blue[position])
        }
        transform.pixels(of: block, into: &pixels)
        lastDrawn = number
    }
}

/// Walks over the tiles of a rectangle, row by row.
private struct Scan {
    private let rect: ScreenRect
    private let tilesAcross: Int
    private var rowStart: Int
    private var x = 0
    private var y = 0
    /// The tile's number on the whole screen.
    private(set) var index: Int

    init(_ rect: ScreenRect, tilesAcross: Int) {
        self.rect = rect
        self.tilesAcross = tilesAcross
        rowStart = rect.origin.y / 8 * tilesAcross + rect.origin.x / 8
        index = rowStart
    }

    /// Smaller than a tile at the right and bottom edges.
    var place: ScreenRect {
        ScreenRect(
            origin: ScreenPoint(x: rect.origin.x + x, y: rect.origin.y + y),
            size: ScreenSize(width: min(8, rect.size.width - x), height: min(8, rect.size.height - y))
        )
    }

    /// The tile's first pixel, counted over the whole screen.
    func pixel(in size: ScreenSize) -> Int {
        (rect.origin.y + y) * size.width + rect.origin.x + x
    }

    /// - Returns: `false` after the last tile.
    mutating func advance() -> Bool {
        x += 8
        index += 1
        guard x >= rect.size.width else { return true }
        x = 0
        y += 8
        rowStart += tilesAcross
        index = rowStart
        return y < rect.size.height
    }
}
