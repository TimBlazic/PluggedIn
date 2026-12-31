import Foundation

/// The messages Mac Screen Sharing uses for the clipboard. It ignores the standard ones.
///
/// Apple doesn't document them. The layout follows measurements published by the ssh-tunnel-manager
/// (https://github.com/JustCodePL/ssh-tunnel-manager/pull/88) and isharescreen projects.
enum MacPasteboard {
    static let statusMessage: UInt8 = 0x14
    static let contentMessage: UInt8 = 0x1F
    static let changedStatus = 2

    struct Content: Equatable {
        /// Empty in an archive that holds only types.
        var text: String
        var isPrivate = false
    }

    private static let textType = Array("public.utf8-plain-text".utf8)
    /// Marks passwords, by an agreement between password managers: https://nspasteboard.org
    private static let privateTypes = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        .map { Array($0.utf8) }
    private static let maximumEntries = 1024

    /// Says which of Apple's messages we understand, then asks to hear about clipboard changes.
    static let startWatching: [UInt8] = {
        var viewerInfo = [UInt8](repeating: 0, count: 66)
        viewerInfo[0] = 0x21
        viewerInfo[3] = UInt8(viewerInfo.count - 4)
        // One bit per message number, highest bit first.
        let knownMessages = 34
        viewerInfo[knownMessages + Int(statusMessage) / 8] = 0x80 >> (statusMessage % 8)
        return viewerInfo + [0x15, 0, 0, 1, 0, 0, 0, 0]
    }()

    /// Asks for the clipboard, or only for the types of content on it.
    static func fetch(typesOnly: Bool) -> [UInt8] {
        [0x0B, typesOnly ? 1 : 0, 0, 0, 0, 0, 0, 0]
    }

    static func content(_ text: String) -> [UInt8]? {
        let archive =
            RFBMessage.uint32(1) + counted(textType) + RFBMessage.uint32(0) + RFBMessage.uint32(0)
            + counted(Array(text.utf8))
        guard let packed = ZlibDeflater.flushedStream(archive) else { return nil }
        return [contentMessage, 0, 0, 0] + RFBMessage.uint32(0) + RFBMessage.uint32(UInt32(archive.count))
            + RFBMessage.uint32(UInt32(packed.count)) + packed
    }

    /// Finds the text in a clipboard archive.
    static func content(in packed: [UInt8], archiveSize: Int) throws(RFBError) -> Content? {
        guard archiveSize > 0 else { return nil }
        let inflater = try ZlibInflater()
        inflater.beginMessage(packed)
        var archive = ArchiveReader(bytes: try inflater.bytes(archiveSize))

        var text: String?
        var isPrivate = false
        for _ in 0..<(try archive.count(upTo: maximumEntries)) {
            let type = try archive.field()
            _ = try archive.uint32()
            for _ in 0..<(try archive.count(upTo: maximumEntries)) {
                _ = try archive.field()
                _ = try archive.field()
            }
            let content = try archive.field()
            if text == nil, type.elementsEqual(textType) { text = String(bytes: content, encoding: .utf8) }
            if privateTypes.contains(where: type.elementsEqual) { isPrivate = true }
        }
        return text.map { Content(text: $0, isPrivate: isPrivate) }
    }

    private static func counted(_ bytes: [UInt8]) -> [UInt8] {
        RFBMessage.uint32(UInt32(bytes.count)) + bytes
    }

    private struct ArchiveReader {
        private var rest: ArraySlice<UInt8>

        init(bytes: [UInt8]) {
            rest = bytes[...]
        }

        mutating func uint32() throws(RFBError) -> Int {
            try take(4).reduce(0) { $0 << 8 | Int($1) }
        }

        mutating func count(upTo limit: Int) throws(RFBError) -> Int {
            let count = try uint32()
            guard count <= limit else { throw .malformed }
            return count
        }

        mutating func field() throws(RFBError) -> ArraySlice<UInt8> {
            try take(uint32())
        }

        private mutating func take(_ count: Int) throws(RFBError) -> ArraySlice<UInt8> {
            guard count <= rest.count else { throw .malformed }
            defer { rest = rest.dropFirst(count) }
            return rest.prefix(count)
        }
    }
}
