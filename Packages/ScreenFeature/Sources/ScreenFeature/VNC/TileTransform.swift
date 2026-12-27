/// The coefficients of one 8 by 8 tile, in rows.
struct TileBlock {
    var luminance = [64 of Int16](repeating: 0)
    var blue = [64 of Int16](repeating: 0)
    var red = [64 of Int16](repeating: 0)
}

/// What JPEG does after unpacking: dequantizing, the inverse cosine transform and the color conversion.
struct TileTransform {
    typealias Row = SIMD8<Int32>

    private let luminance: [8 of Row]
    private let chrominance: [8 of Row]

    /// - Parameter tables: 64 factors for luminance and 64 for both chrominances.
    init?(tables: ArraySlice<UInt8>) {
        guard tables.count == 128 else { return nil }
        let factors = Array(tables)
        luminance = [8 of Row] { row in Row { Int32(factors[row * 8 + $0]) } }
        chrominance = [8 of Row] { row in Row { Int32(factors[64 + row * 8 + $0]) } }
    }

    func pixels(of block: TileBlock, into pixels: inout [64 of UInt32]) {
        let y = Self.samples(block.luminance, luminance)
        let cb = Self.samples(block.blue, chrominance)
        let cr = Self.samples(block.red, chrominance)
        for row in 0..<8 {
            let colors = Self.colors(y: y[row], cb: cb[row], cr: cr[row])
            for column in 0..<8 { pixels[row * 8 + column] = colors[column] }
        }
    }

    /// - Returns: The color as 0xFFRRGGBB.
    static func color(y: Int, cb: Int, cr: Int) -> UInt32 {
        colors(y: Row(repeating: Int32(y)), cb: Row(repeating: Int32(cb)), cr: Row(repeating: Int32(cr)))[0]
    }

    private static func colors(y: Row, cb: Row, cr: Row) -> SIMD8<UInt32> {
        let (blue, red) = (cb &- 128, cr &- 128)
        let half = Row(repeating: 1 << 15)
        let r = y &+ (red &* 91_881 &+ half) &>> 16
        let g = y &+ (red &* -46_802 &+ blue &* -22_554 &+ half) &>> 16
        let b = y &+ (blue &* 116_130 &+ half) &>> 16
        let packed = limited(r) &<< 16 | limited(g) &<< 8 | limited(b)
        return SIMD8<UInt32>(truncatingIfNeeded: packed) | 0xFF00_0000
    }

    private static func limited(_ values: Row) -> Row {
        values.clamped(lowerBound: Row(repeating: 0), upperBound: Row(repeating: 255))
    }

    /// The integer transform of the JPEG reference library (`jidctint.c`), on eight columns at once.
    private static func samples(_ coefficients: [64 of Int16], _ factors: [8 of Row]) -> [8 of Row] {
        var rows = [8 of Row] { row in Row { Int32(coefficients[row * 8 + $0]) } &* factors[row] }
        pass(&rows, descale: 11)
        transpose(&rows)
        pass(&rows, descale: 18)
        transpose(&rows)
        for row in 0..<8 { rows[row] = limited(rows[row] &+ 128) }
        return rows
    }

    private static func pass(_ v: inout [8 of Row], descale: Int32) {
        let half = Row(repeating: 1 << (descale - 1))
        let shift = Row(repeating: descale)

        let even = (v[2] &+ v[6]) &* 4433
        let even2 = even &- v[6] &* 15137
        let even3 = even &+ v[2] &* 6270
        let sum = (v[0] &+ v[4]) &<< 13
        let difference = (v[0] &- v[4]) &<< 13
        let a0 = sum &+ even3 &+ half
        let a3 = sum &- even3 &+ half
        let a1 = difference &+ even2 &+ half
        let a2 = difference &- even2 &+ half

        let z5 = (v[7] &+ v[3] &+ v[5] &+ v[1]) &* 9633
        let z1 = (v[7] &+ v[1]) &* -7373
        let z2 = (v[5] &+ v[3]) &* -20995
        let z3 = (v[7] &+ v[3]) &* -16069 &+ z5
        let z4 = (v[5] &+ v[1]) &* -3196 &+ z5
        let b0 = v[7] &* 2446 &+ z1 &+ z3
        let b1 = v[5] &* 16819 &+ z2 &+ z4
        let b2 = v[3] &* 25172 &+ z2 &+ z3
        let b3 = v[1] &* 12299 &+ z1 &+ z4

        v[0] = (a0 &+ b3) &>> shift
        v[1] = (a1 &+ b2) &>> shift
        v[2] = (a2 &+ b1) &>> shift
        v[3] = (a3 &+ b0) &>> shift
        v[4] = (a3 &- b0) &>> shift
        v[5] = (a2 &- b1) &>> shift
        v[6] = (a1 &- b2) &>> shift
        v[7] = (a0 &- b3) &>> shift
    }

    private static func transpose(_ v: inout [8 of Row]) {
        for half in [4, 2, 1] {
            for row in 0..<8 where row & half == 0 {
                let (a, b) = (v[row], v[row + half])
                switch half {
                case 4:
                    v[row] = Row(lowHalf: a.lowHalf, highHalf: b.lowHalf)
                    v[row + half] = Row(lowHalf: a.highHalf, highHalf: b.highHalf)
                case 2:
                    v[row] = Row(a[0], a[1], b[0], b[1], a[4], a[5], b[4], b[5])
                    v[row + half] = Row(a[2], a[3], b[2], b[3], a[6], a[7], b[6], b[7])
                default:
                    v[row] = Row(a[0], b[0], a[2], b[2], a[4], b[4], a[6], b[6])
                    v[row + half] = Row(a[1], b[1], a[3], b[3], a[5], b[5], a[7], b[7])
                }
            }
        }
    }
}

extension SIMD8 where Scalar: FixedWidthInteger {
    fileprivate init(_ scalar: (Int) -> Scalar) {
        self.init(
            scalar(0),
            scalar(1),
            scalar(2),
            scalar(3),
            scalar(4),
            scalar(5),
            scalar(6),
            scalar(7)
        )
    }
}
