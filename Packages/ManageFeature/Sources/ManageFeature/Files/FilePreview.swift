import Foundation
import ImageIO
import PluggedInCore
import UniformTypeIdentifiers

/// What the app shows when a file is opened.
enum FilePreview: Sendable {
    case text(String, isCut: Bool)
    case image(CGImage)
    /// Shown by iOS, which needs a copy on the phone for that.
    case document(DownloadedFile)

    static let maximumTextBytes = 64 * 1024
    static let maximumImageBytes = 10 * 1024 * 1024
    static let maximumDocumentBytes = 100 * 1024 * 1024
    private static let maximumPixels = 60_000_000
    private static let shownPixels = 4096
    /// Common formats only. Others would open rarely used decoders to files from a computer.
    private static let imageTypes: Set<UTType> = [.jpeg, .png, .heic, .gif, .webP, .tiff, .bmp]

    private static let documentTypes = Set(
        [
            "pdf", "rtf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
            "mp3", "m4a", "wav", "aiff", "mp4", "m4v", "mov",
        ].compactMap { UTType(filenameExtension: $0) }
    )

    static func load(
        _ file: RemoteFile,
        from files: any RemoteFileSystem,
        into parent: URL = TemporaryFolder.parent,
        progress: @escaping TransferProgress = { _, _ in }
    ) async throws -> FilePreview {
        if isDocument(file.path.name) {
            guard (file.size ?? 0) <= maximumDocumentBytes else { throw tooLarge }
            return .document(
                try await FileTransfer.download(
                    file,
                    from: files,
                    into: parent,
                    maximumBytes: Int64(maximumDocumentBytes),
                    progress: progress
                )
            )
        }
        if type(of: file.path.name).map(imageTypes.contains) ?? false {
            guard (file.size ?? 0) <= maximumImageBytes else { throw tooLarge }
            let data = try await files.read(file.path, maximumBytes: maximumImageBytes + 1)
            guard data.count <= maximumImageBytes else { throw tooLarge }
            return .image(try await decodeImage(data, pixels: shownPixels))
        }
        let data = try await files.read(file.path, maximumBytes: maximumTextBytes + 1)
        return try text(from: data)
    }

    private static let tooLarge = ManageError.failed(
        "This file is too large to preview. You can download it."
    )
    private static let unreadable = ManageError.failed(
        "There is no preview for this file. You can download it."
    )

    static func isDocument(_ name: String) -> Bool {
        type(of: name).map(documentTypes.contains) ?? false
    }

    private static func type(of name: String) -> UTType? {
        UTType(filenameExtension: (name as NSString).pathExtension)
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

    /// - Parameter onlyEmbedded: Uses only the thumbnail inside the file, for data that is cut off.
    @concurrent
    static func decodeImage(
        _ data: Data,
        pixels: Int,
        onlyEmbedded: Bool = false
    ) async throws -> CGImage {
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
            kCGImageSourceCreateThumbnailFromImageAlways: !onlyEmbedded,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw unreadable
        }
        return image
    }
}
