/// Clipboard text the way Windows stores it: UTF-16, little endian, with CRLF between lines.
enum ClipboardText {
    static func decode(_ bytes: some Collection<UInt8>) -> String {
        var units: [UInt16] = []
        units.reserveCapacity(bytes.count / 2)
        var iterator = bytes.makeIterator()
        while let low = iterator.next(), let high = iterator.next() {
            let unit = UInt16(low) | UInt16(high) << 8
            if unit == 0 { break }
            units.append(unit)
        }
        return String(decoding: units, as: UTF16.self).replacing("\r\n", with: "\n")
    }

    static func encode(_ text: String) -> [UInt8] {
        text.replacing("\r\n", with: "\n").replacing("\n", with: "\r\n").utf16
            .flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] }
    }
}
