import Foundation
import PluggedInCore

/// The messages the phone sends.
enum RFBMessage {
    enum Encoding: Int32, CaseIterable {
        /// Apple's own, which only Macs know.
        case appleTiles = 0x3F3
        case zrle = 16
        case copyRect = 1
        case raw = 0
        case desktopSize = -223
        case lastRect = -224
        case extendedDesktopSize = -308
    }

    /// 32-bit little-endian pixels with 8 bits per color, which matches the BGRA surface.
    static let setPixelFormat: [UInt8] =
        [0, 0, 0, 0] + [32, 24, 0, 1] + [0, 255, 0, 255, 0, 255] + [16, 8, 0] + [0, 0, 0]

    /// The computer uses the first encoding it knows.
    static func setEncodings(withAppleTiles: Bool) -> [UInt8] {
        let encodings = Encoding.allCases.filter { withAppleTiles || $0 != .appleTiles }
        return [2, 0] + uint16(encodings.count)
            + encodings.flatMap { uint32(UInt32(bitPattern: $0.rawValue)) }
    }

    static func updateRequest(for size: ScreenSize, incremental: Bool) -> [UInt8] {
        [3, incremental ? 1 : 0] + uint16(0) + uint16(0) + uint16(size.width) + uint16(size.height)
    }

    static func key(_ keysym: UInt32, isDown: Bool) -> [UInt8] {
        [4, isDown ? 1 : 0, 0, 0] + uint32(keysym)
    }

    static func pointer(_ point: ScreenPoint, buttonMask: UInt8) -> [UInt8] {
        [5, buttonMask] + uint16(point.x) + uint16(point.y)
    }

    /// The protocol allows only Latin-1 here, so other letters lose their accents or become "?".
    static func clipboard(_ text: String) -> [UInt8] {
        let latin1 = text.data(using: .isoLatin1, allowLossyConversion: true) ?? Data()
        return [6, 0, 0, 0] + uint32(UInt32(latin1.count)) + latin1
    }

    static func uint16(_ value: Int) -> [UInt8] {
        let value = UInt16(clamping: value)
        return [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    static func uint32(_ value: UInt32) -> [UInt8] {
        [24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) }
    }
}

extension PointerButtons {
    /// VNC numbers the middle button before the right one.
    var vncMask: UInt8 {
        (contains(.primary) ? 1 : 0) | (contains(.middle) ? 2 : 0) | (contains(.secondary) ? 4 : 0)
    }
}
