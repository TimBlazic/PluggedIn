import Foundation

/// A folder for one downloaded file. iOS encrypts it while the phone is locked.
struct TemporaryFolder: Sendable {
    static let parent = FileManager.default.temporaryDirectory.appending(
        path: "Downloads",
        directoryHint: .isDirectory
    )

    let url: URL

    /// - Parameter parent: Where to make the folder. Tests use their own.
    init(in parent: URL = Self.parent) throws {
        url = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
    }

    /// Protects a file that something else wrote here.
    func protect(_ file: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: file.path
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes what an earlier launch couldn't, for example because the app was closed during a download.
    /// It runs once, before this launch downloads anything.
    static func removeLeftovers() { _ = cleanup }

    private static let cleanup: Void = {
        try? FileManager.default.removeItem(at: parent)
    }()
}
