import CoreGraphics
import Foundation
import PluggedInCore

/// Small pictures of files, for the rows on screen. They stay in memory and go away with the folder screen.
///
/// A Mac draws them itself, so only the small picture is sent. From other computers the app reads the start of
/// an image, which is enough for a small one and for a photo with a thumbnail inside.
@MainActor
final class Thumbnails {
    private struct Key: Hashable {
        var path: RemotePath
        var size: Int64?
        var modified: Date?
    }

    static let maximumBytes = 256 * 1024
    private static let pixels = 180
    private static let maximumCount = 500
    private static let maximumLoads = 3

    private let runner: HostRunner
    private let openFiles: () async throws -> any RemoteFileSystem
    /// A file without a picture is kept as `nil`, so that it isn't asked for again.
    private var known: [Key: CGImage?] = [:]
    private var loads = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(runner: HostRunner, openFiles: @escaping () async throws -> any RemoteFileSystem) {
        self.runner = runner
        self.openFiles = openFiles
    }

    /// Cancel the task when the row leaves the screen.
    func thumbnail(for file: RemoteFile) async -> CGImage? {
        guard file.kind == .file, FileType(name: file.path.name).hasThumbnail else { return nil }
        let key = Key(path: file.path, size: file.size, modified: file.modified)
        if let image = known[key] { return image }

        await takeTurn()
        defer { endTurn() }
        if let image = known[key] { return image }
        guard !Task.isCancelled else { return nil }
        do {
            let image = try await load(file)
            if known.count >= Self.maximumCount { known.removeAll() }
            known[key] = .some(image)
            return image
        } catch {
            // The connection may work again the next time the row appears.
            return nil
        }
    }

    func removeAll() {
        known.removeAll()
    }

    private func load(_ file: RemoteFile) async throws -> CGImage? {
        if let command = runner.system.thumbnailCommand(for: file.path, pixels: Self.pixels) {
            let result = try await runner.run(command)
            return try? await FilePreview.decodeImage(result.standardOutput, pixels: Self.pixels)
        }
        guard FileType(name: file.path.name) == .image else { return nil }
        let data = try await openFiles().read(file.path, maximumBytes: Self.maximumBytes)
        let isWhole = file.size.map { $0 <= Self.maximumBytes } ?? false
        return try? await FilePreview.decodeImage(data, pixels: Self.pixels, onlyEmbedded: !isWhole)
    }

    // MARK: Taking turns

    /// A server allows only a few channels at a time, and other features need some too.
    private func takeTurn() async {
        if loads < Self.maximumLoads {
            loads += 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    /// The row that asked last goes first, because it is the most likely to be on screen still.
    private func endTurn() {
        if let next = waiting.popLast() {
            next.resume()
        } else {
            loads -= 1
        }
    }
}
