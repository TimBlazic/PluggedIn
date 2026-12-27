import Foundation
import ImageIO
import PluggedInCore
import UniformTypeIdentifiers

/// The part of a file the app shows without saving it on the phone.
enum FilePreview: Sendable {
    case text(String, isCut: Bool)
    case image(CGImage)

    static let maximumTextBytes = 64 * 1024
    static let maximumImageBytes = 10 * 1024 * 1024
    private static let maximumPixels = 60_000_000
    private static let shownPixels = 2048
    /// Common formats only. Others would open rarely used decoders to files from a computer.
    private static let imageTypes: Set<UTType> = [.jpeg, .png, .heic, .gif, .webP, .tiff, .bmp]

    static func load(_ file: RemotePath, size: Int64?, from files: any RemoteFileSystem) async throws
        -> FilePreview
    {
        if looksLikeImage(file.name) {
            guard (size ?? 0) <= maximumImageBytes else { throw tooLarge }
            let data = try await files.read(file, maximumBytes: maximumImageBytes + 1)
            guard data.count <= maximumImageBytes else { throw tooLarge }
            return .image(try await decodeImage(data))
        }
        let data = try await files.read(file, maximumBytes: maximumTextBytes + 1)
        return try text(from: data)
    }

    private static let tooLarge = ManageError.failed(
        "This picture is too large to preview. You can download it."
    )
    private static let unreadable = ManageError.failed(
        "There is no preview for this file. You can download it."
    )

    private static func looksLikeImage(_ name: String) -> Bool {
        UTType(filenameExtension: (name as NSString).pathExtension).map(imageTypes.contains) ?? false
    }

    static func text(from data: Data) throws(ManageError) -> FilePreview {
        let isCut = data.count > maximumTextBytes
        let shown = data.prefix(maximumTextBytes)
        guard let text = decodeText(shown, isCut: isCut) else { throw unreadable }
        return .text(DisplayText.block(text), isCut: isCut)
    }

    private static func decodeText(_ data: Data, isCut: Bool) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.prefix(data.count & ~1), encoding: .utf16)
        }
        guard !data.contains(0) else { return nil }
        // The cut can fall inside a character, which takes up to four bytes.
        for dropped in 0...(isCut ? 3 : 0) {
            if let text = String(data: data.dropLast(dropped), encoding: .utf8) { return text }
        }
        return String(data: data, encoding: .windowsCP1252)
    }

    @concurrent
    private static func decodeImage(_ data: Data) async throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
            imageTypes.contains(type),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw unreadable }
        // A small file can unpack into a picture that fills the phone's memory.
        guard width <= maximumPixels / height else { throw tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: shownPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw unreadable
        }
        return image
    }
}
