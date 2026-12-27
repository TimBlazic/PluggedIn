import Foundation
import PluggedInCore

/// A file that was downloaded for sharing or showing. Call ``discard()`` when the owner is done with it.
struct DownloadedFile: Identifiable, Sendable {
    let url: URL
    fileprivate let folder: TemporaryFolder

    var id: URL { url }
    func discard() { folder.remove() }
}

enum FileTransfer {
    static func download(
        _ file: RemoteFile,
        from files: any RemoteFileSystem,
        into parent: URL = TemporaryFolder.parent,
        progress: @escaping TransferProgress
    ) async throws -> DownloadedFile {
        let folder = try TemporaryFolder(in: parent)
        do {
            let url = folder.url.appending(
                path: FileNames.local(from: file.path.name),
                directoryHint: .notDirectory
            )
            try await files.download(file.path, to: url, progress: progress)
            try Task.checkCancellation()
            try folder.protect(url)
            return DownloadedFile(url: url, folder: folder)
        } catch {
            folder.remove()
            throw error
        }
    }

    /// Uploads under a temporary name and renames at the end, so a stopped upload never looks like a
    /// complete file, and cleaning up can't delete anything that isn't ours.
    static func upload(
        _ source: URL,
        to destination: RemotePath,
        on files: any RemoteFileSystem,
        progress: @escaping TransferProgress
    ) async throws {
        guard let folder = destination.parent,
            let partial = folder.appending(".pluggedin-\(UUID().uuidString).part")
        else { throw RemoteFileError.notFound }
        do {
            try await files.upload(source, to: partial, progress: progress)
            try Task.checkCancellation()
            try await files.move(partial, to: destination)
        } catch {
            // A new task, because this one may be cancelled and would refuse to clean up.
            await Task { try? await files.delete(RemoteFile(path: partial, kind: .file)) }.value
            throw error
        }
    }
}
