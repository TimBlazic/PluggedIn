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
        maximumBytes: Int64? = nil,
        progress: @escaping TransferProgress
    ) async throws -> DownloadedFile {
        let folder = try TemporaryFolder(in: parent)
        do {
            let url = folder.url.appending(
                path: FileNames.local(from: file.path.name),
                directoryHint: .notDirectory
            )
            try await files.download(file.path, to: url, maximumBytes: maximumBytes, progress: progress)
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
    ///
    /// - Parameter replaced: The file that makes room. It is deleted only once the new one is in its place, which
    ///   gets the same permissions, so that a private file stays private.
    static func upload(
        _ source: URL,
        to destination: RemotePath,
        replacing replaced: RemoteFile? = nil,
        on files: any RemoteFileSystem,
        progress: @escaping TransferProgress
    ) async throws {
        guard let folder = destination.parent,
            let partial = folder.appending(".pluggedin-\(UUID().uuidString).part")
        else { throw RemoteFileError.notFound }
        do {
            try await files.upload(
                source,
                to: partial,
                // Those of a link say nothing about the file it points to.
                permissions: replaced?.kind == .file ? replaced?.permissions : nil,
                progress: progress
            )
            try Task.checkCancellation()
            if let replaced {
                // A new task, so that cancelling can't stop halfway through the exchange.
                try await Task { try await exchange(replaced, for: partial, at: destination, on: files) }
                    .value
            } else {
                try await files.move(partial, to: destination)
            }
        } catch {
            // A new task, because this one may be cancelled and would refuse to clean up.
            await Task { try? await files.delete(RemoteFile(path: partial, kind: .file)) }.value
            throw error
        }
    }

    private static func exchange(
        _ old: RemoteFile,
        for new: RemotePath,
        at destination: RemotePath,
        on files: any RemoteFileSystem
    ) async throws {
        guard let backup = old.path.parent?.appending(".pluggedin-\(UUID().uuidString).old") else {
            throw RemoteFileError.notFound
        }
        try await files.move(old.path, to: backup)
        do {
            try await files.move(new, to: destination)
        } catch {
            try? await files.move(backup, to: old.path)
            throw error
        }
        try await files.delete(RemoteFile(path: backup, kind: old.kind))
    }
}
