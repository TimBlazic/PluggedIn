import Foundation
import PluggedInCore
import Testing
import UIKit

@testable import ManageFeature

@MainActor
struct ThumbnailTests {
    private func thumbnails(
        _ host: Host = .mac,
        _ connector: ScriptedConnector = ScriptedConnector(),
        _ files: any RemoteFileSystem = InMemoryFileSystem()
    ) -> Thumbnails {
        Thumbnails(runner: HostRunner(host: host, connector: connector)) { files }
    }

    private func file(_ name: String, size: Int = 100) throws -> RemoteFile {
        RemoteFile(path: try #require(RemotePath("/Users/demo/\(name)")), kind: .file, size: Int64(size))
    }

    private var png: Data {
        UIGraphicsImageRenderer(size: CGSize(width: 90, height: 60)).pngData { $0.fill(.infinite) }
    }

    @Test(arguments: [
        ("a.JPG", FileType.image), ("a.pdf", .pdf), ("a.mov", .video), ("a.docx", .document),
        ("a.pages", .document), ("a.xlsx", .spreadsheet), ("a.zip", .archive), ("a.swift", .code),
        ("a.txt", .text), ("a.mp3", .audio), ("a", .other), ("a.unknown", .other),
    ])
    func recognizesTypes(name: String, type: FileType) {
        #expect(FileType(name: name) == type)
    }

    @Test func theMacDrawsAFileOnce() async throws {
        let connector = ScriptedConnector([
            .success(CommandResult(exitStatus: 0, standardOutput: png))
        ])
        let thumbnails = thumbnails(.mac, connector)
        let file = try file("it's.pdf")
        #expect(await thumbnails.thumbnail(for: file) != nil)
        #expect(await thumbnails.thumbnail(for: file) != nil)
        #expect(connector.commands.count == 1)
        guard case .script(let script) = connector.commands[0].body else { return }
        #expect(script.contains(#"'/Users/demo/it'\''s.pdf'"#))
    }

    @Test func aFileWithoutAPictureIsNotAskedForAgain() async throws {
        let connector = ScriptedConnector([.success(output("not a picture"))])
        let thumbnails = thumbnails(.mac, connector)
        for _ in 1...2 { #expect(await thumbnails.thumbnail(for: try file("a.pdf")) == nil) }
        #expect(await thumbnails.thumbnail(for: try file("a.zip")) == nil)
        #expect(connector.commands.count == 1)
    }

    @Test func aLostConnectionIsTriedAgain() async throws {
        let connector = ScriptedConnector([
            .failure(HostConnectionError.closed), .success(CommandResult(exitStatus: 0, standardOutput: png)),
        ])
        let thumbnails = thumbnails(.mac, connector)
        #expect(await thumbnails.thumbnail(for: try file("a.png")) == nil)
        #expect(await thumbnails.thumbnail(for: try file("a.png")) != nil)
    }

    @Test func manyRowsLoadAFewAtATimeAndAllFinish() async throws {
        let thumbnails = thumbnails()
        let files = try (1...20).map { try file("\($0).png") }
        await withTaskGroup { group in
            for file in files { group.addTask { _ = await thumbnails.thumbnail(for: file) } }
        }
    }

    // MARK: Without Quick Look

    private func jpeg(side: Int) throws -> Data {
        var generator = SystemRandomNumberGenerator()
        let bytes = Data((0..<side * side * 4).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let provider = try #require(CGDataProvider(data: bytes as CFData))
        let image = try #require(
            CGImage(
                width: side,
                height: side,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        )
        return try #require(UIImage(cgImage: image).jpegData(compressionQuality: 0.8))
    }

    /// Puts a small picture where a camera does, in the photo's Exif data.
    private func embed(_ thumbnail: Data, in photo: Data) -> Data {
        func number(_ value: Int, bytes: Int) -> [UInt8] {
            (0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        func entry(_ tag: Int, type: Int, _ value: [UInt8]) -> [UInt8] {
            number(tag, bytes: 2) + number(type, bytes: 2) + number(1, bytes: 4) + value
        }
        // An empty first directory at 8, then the one for the thumbnail at 14, then the thumbnail at 56.
        var exif: [UInt8] = Array("MM".utf8) + number(42, bytes: 2) + number(8, bytes: 4)
        exif += number(0, bytes: 2) + number(14, bytes: 4) + number(3, bytes: 2)
        exif += entry(0x0103, type: 3, number(6, bytes: 2) + [0, 0])
        exif += entry(0x0201, type: 4, number(56, bytes: 4))
        exif += entry(0x0202, type: 4, number(thumbnail.count, bytes: 4))
        exif += number(0, bytes: 4) + thumbnail
        let segment = Array("Exif\0\0".utf8) + exif
        let marker: [UInt8] = [0xFF, 0xE1] + number(segment.count + 2, bytes: 2)
        return photo[..<2] + Data(marker + segment) + photo[2...]
    }

    @Test func usesTheThumbnailInsideALargePhoto() async throws {
        let photo = try jpeg(side: 1000)
        #expect(photo.count > Thumbnails.maximumBytes)
        let whole: Data = embed(try jpeg(side: 120), in: photo)
        let start = whole.prefix(Thumbnails.maximumBytes)
        let image = try await FilePreview.decodeImage(start, pixels: 180, onlyEmbedded: true)
        #expect(image.width == 120)
    }

    @Test func aCutPhotoWithoutAThumbnailShowsNoHalfPicture() async throws {
        let start = try jpeg(side: 1000).prefix(Thumbnails.maximumBytes)
        await #expect(throws: ManageError.self) {
            try await FilePreview.decodeImage(start, pixels: 180, onlyEmbedded: true)
        }
    }

    @Test func otherComputersSendOnlyImages() async throws {
        let connector = ScriptedConnector()
        let files = InMemoryFileSystem(files: ["a.png": "not a picture"])
        let thumbnails = thumbnails(.linux, connector, files)
        #expect(await thumbnails.thumbnail(for: try file("a.png")) == nil)
        #expect(await thumbnails.thumbnail(for: try file("a.pdf")) == nil)
        #expect(connector.commands.isEmpty)
    }
}
