/// Raises numbers to a power modulo an odd number, for the Diffie-Hellman login of Mac Screen Sharing.
///
/// CryptoKit has no finite field Diffie-Hellman. The steps taken depend only on the lengths, never on the
/// secret exponent. All numbers are big-endian bytes.
struct ModularExponentiation {
    private typealias Limbs = [UInt64]

    private let byteCount: Int
    private let modulus: Limbs
    /// -modulus⁻¹ mod 2⁶⁴
    private let inverse: UInt64
    /// 2^(2 × 64 × limb count) mod modulus
    private let squaredRadix: Limbs

    /// Returns `nil` unless the modulus is odd and uses its full length.
    init?(modulus bytes: [UInt8]) {
        guard let first = bytes.first, let last = bytes.last, first >= 0x80, last & 1 == 1 else { return nil }
        byteCount = bytes.count
        let modulus = Self.limbs(bytes, count: (bytes.count + 7) / 8)
        self.modulus = modulus

        // Newton's iteration doubles the number of correct low bits each time.
        var inverse: UInt64 = 1
        for _ in 0..<6 { inverse &*= 2 &- modulus[0] &* inverse }
        self.inverse = 0 &- inverse

        var power = Limbs(repeating: 0, count: modulus.count)
        power[0] = 1
        for _ in 0..<(2 * 64 * modulus.count) {
            let carry = Self.shiftLeft(&power)
            Self.reduce(&power, carry: carry, modulus: modulus)
        }
        squaredRadix = power
    }

    /// Returns `nil` if the base is not smaller than the modulus.
    func power(_ base: [UInt8], _ exponent: [UInt8]) -> [UInt8]? {
        guard base.count <= byteCount else { return nil }
        let base = Self.limbs(base, count: modulus.count)
        guard Self.isLess(base, modulus) else { return nil }

        var one = Limbs(repeating: 0, count: modulus.count)
        one[0] = 1
        let factor = multiply(base, squaredRadix)
        var result = multiply(one, squaredRadix)
        for byte in exponent {
            for bit in (0..<8).reversed() {
                result = multiply(result, result)
                let product = multiply(result, factor)
                let mask = 0 &- UInt64(byte >> bit & 1)
                for index in result.indices {
                    result[index] ^= mask & (result[index] ^ product[index])
                }
            }
        }
        return bytes(multiply(result, one))
    }

    /// Montgomery multiplication: a × b ÷ 2^(64 × limb count) mod modulus.
    private func multiply(_ a: Limbs, _ b: Limbs) -> Limbs {
        let count = modulus.count
        var sum = Limbs(repeating: 0, count: count)
        var top: UInt64 = 0
        for digit in b {
            var carry: UInt64 = 0
            for index in 0..<count {
                (carry, sum[index]) = Self.multiplyAdd(a[index], digit, sum[index], carry)
            }
            let (upper, overflow) = top.addingReportingOverflow(carry)

            let factor = sum[0] &* inverse
            var low: UInt64
            (carry, low) = Self.multiplyAdd(factor, modulus[0], sum[0], 0)
            for index in 1..<count {
                (carry, low) = Self.multiplyAdd(factor, modulus[index], sum[index], carry)
                sum[index - 1] = low
            }
            let (last, lastOverflow) = upper.addingReportingOverflow(carry)
            sum[count - 1] = last
            top = (overflow ? 1 : 0) + (lastOverflow ? 1 : 0)
        }
        Self.reduce(&sum, carry: top, modulus: modulus)
        return sum
    }

    /// x × y + a + b, which always fits in two limbs.
    private static func multiplyAdd(
        _ x: UInt64,
        _ y: UInt64,
        _ a: UInt64,
        _ b: UInt64
    ) -> (high: UInt64, low: UInt64) {
        let product = x.multipliedFullWidth(by: y)
        let (first, firstOverflow) = product.low.addingReportingOverflow(a)
        let (second, secondOverflow) = first.addingReportingOverflow(b)
        let high = product.high &+ (firstOverflow ? 1 : 0) &+ (secondOverflow ? 1 : 0)
        return (high, second)
    }

    /// Subtracts the modulus once if the value, including its carry, isn't smaller.
    private static func reduce(_ value: inout Limbs, carry: UInt64, modulus: Limbs) {
        var difference = value
        var borrow: UInt64 = 0
        for index in value.indices {
            let (first, firstOverflow) = value[index].subtractingReportingOverflow(modulus[index])
            let (second, secondOverflow) = first.subtractingReportingOverflow(borrow)
            difference[index] = second
            borrow = (firstOverflow ? 1 : 0) | (secondOverflow ? 1 : 0)
        }
        let keepsValue = 0 &- (borrow & (carry ^ 1))
        for index in value.indices {
            value[index] = difference[index] ^ (keepsValue & (difference[index] ^ value[index]))
        }
    }

    private static func shiftLeft(_ value: inout Limbs) -> UInt64 {
        var carry: UInt64 = 0
        for index in value.indices {
            let next = value[index] >> 63
            value[index] = value[index] << 1 | carry
            carry = next
        }
        return carry
    }

    private static func isLess(_ a: Limbs, _ b: Limbs) -> Bool {
        for index in a.indices.reversed() where a[index] != b[index] {
            return a[index] < b[index]
        }
        return false
    }

    private static func limbs(_ bytes: [UInt8], count: Int) -> Limbs {
        var limbs = Limbs(repeating: 0, count: count)
        for (position, byte) in bytes.reversed().enumerated() {
            limbs[position / 8] |= UInt64(byte) << (8 * (position % 8))
        }
        return limbs
    }

    private func bytes(_ limbs: Limbs) -> [UInt8] {
        (0..<byteCount).reversed().map { UInt8(truncatingIfNeeded: limbs[$0 / 8] >> (8 * ($0 % 8))) }
    }
}
