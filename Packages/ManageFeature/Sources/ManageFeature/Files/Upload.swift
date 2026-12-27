import CoreTransferable
import Foundation
import PhotosUI
import PluggedInCore
import SwiftUI
import UniformTypeIdentifiers

/// Something the owner picked on the phone.
struct UploadItem: Sendable {
    /// Gives the file to `send`, and cleans up what it needed for that.
    let open: @MainActor (_ send: @MainActor (URL) async throws -> Void) async throws -> Void

    static func file(_ url: URL) -> UploadItem {
        UploadItem { send in
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            try await send(url)
        }
    }

    /// iOS shares only the photos the owner picks, so the app needs no access to the library.
    static func photo(_ photo: PhotosPickerItem) -> UploadItem {
        UploadItem { send in
            guard let copy = try? await photo.loadTransferable(type: PickedPhoto.self) else {
                try Task.checkCancellation()
                throw ManageError.failed("The photo couldn't be read. It may still be in iCloud.")
            }
            defer { copy.folder.remove() }
            try await send(copy.url)
        }
    }
}

/// A copy of a photo or a video. iOS deletes its own as soon as the import ends.
private struct PickedPhoto: Transferable {
    let url: URL
    let folder: TemporaryFolder

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try PickedPhoto(copying: $0.file) }
        FileRepresentation(importedContentType: .image) { try PickedPhoto(copying: $0.file) }
    }

    private init(copying file: URL) throws {
        folder = try TemporaryFolder()
        url = folder.url.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
        do {
            try FileManager.default.copyItem(at: file, to: url)
            try folder.protect(url)
        } catch {
            folder.remove()
            throw error
        }
    }
}

/// What to do with a file whose name is already taken.
enum UploadChoice: Sendable {
    case replace, keepBoth, skip
}

struct UploadConflict: Identifiable {
    let id = UUID()
    let name: String
    /// A file never replaces a folder.
    let canReplace: Bool
    /// The answer also goes for the files that follow.
    let isForAll: Bool
    let answer: (UploadChoice) -> Void
}
