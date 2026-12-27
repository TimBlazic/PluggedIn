import Foundation

/// The computer's files, over SFTP.
public protocol RemoteFileSystem: Sendable {
    func homeDirectory() async throws -> RemotePath
    /// Lists a folder in no particular order, without `.` and `..`.
    func contents(of folder: RemotePath) async throws -> [RemoteFile]
    /// Reads the start of a file, for previews.
    func read(_ file: RemotePath, maximumBytes: Int) async throws -> Data
    /// Downloads to a local file that doesn't exist yet. A failed download leaves no partial file.
    ///
    /// - Parameter maximumBytes: The download fails when the file turns out to be larger. Without it, the file may
    ///   still be only a little larger than the computer first said.
    func download(
        _ file: RemotePath,
        to destination: URL,
        maximumBytes: Int64?,
        progress: @escaping TransferProgress
    ) async throws
    /// Uploads a local file. Fails if the destination exists.
    ///
    /// - Parameter permissions: What the file ends up with. Until it is complete, only its owner can open it.
    ///   `nil` leaves the choice to the computer.
    func upload(
        _ source: URL,
        to destination: RemotePath,
        permissions: UInt16?,
        progress: @escaping TransferProgress
    ) async throws
    func createFolder(at path: RemotePath) async throws
    /// Fails if the destination exists.
    func move(_ source: RemotePath, to destination: RemotePath) async throws
    /// Deletes a file, a link or an empty folder. It never follows a link.
    func delete(_ file: RemoteFile) async throws
    func close() async
}

extension RemoteFileSystem {
    public func download(
        _ file: RemotePath,
        to destination: URL,
        progress: @escaping TransferProgress
    ) async throws {
        try await download(file, to: destination, maximumBytes: nil, progress: progress)
    }

    public func upload(
        _ source: URL,
        to destination: RemotePath,
        progress: @escaping TransferProgress
    ) async throws {
        try await upload(source, to: destination, permissions: nil, progress: progress)
    }
}

/// Reports the bytes moved so far and, when known, the total.
public typealias TransferProgress = @Sendable (_ completed: Int64, _ total: Int64?) -> Void

/// An absolute path in the form SFTP uses on every system: separated by `/`, as in `/C:/Users/Ana`.
public struct RemotePath: Hashable, Sendable, CustomStringConvertible {
    public static let root = RemotePath(components: [])

    public let components: [String]

    private init(components: [String]) {
        self.components = components
    }

    /// Returns `nil` for a relative path and for one that contains `.` or `..`.
    public init?(_ text: String) {
        guard text.utf8.first == UInt8(ascii: "/") else { return nil }
        let components = text.split(separator: "/").map(String.init)
        guard components.allSatisfy(Self.isSafeName) else { return nil }
        self.components = components
    }

    /// Returns `nil` if the name would lead somewhere other than directly inside this folder. File names
    /// come from the computer, so they can't be trusted.
    public func appending(_ name: String) -> RemotePath? {
        guard Self.isSafeName(name), !name.utf8.contains(UInt8(ascii: "/")) else { return nil }
        return RemotePath(components: components + [name])
    }

    public var parent: RemotePath? {
        components.isEmpty ? nil : RemotePath(components: components.dropLast())
    }

    public var name: String { components.last ?? "/" }
    public var description: String { "/" + components.joined(separator: "/") }

    private static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.utf8.contains(0)
    }
}

public struct RemoteFile: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case file
        case folder
        case link
        case other
    }

    public var path: RemotePath
    public var kind: Kind
    public var size: Int64?
    public var modified: Date?
    /// Who may read, write and run it, such as `0o644`. `nil` on Windows, which has no such permissions.
    public var permissions: UInt16?

    public init(
        path: RemotePath,
        kind: Kind,
        size: Int64? = nil,
        modified: Date? = nil,
        permissions: UInt16? = nil
    ) {
        self.path = path
        self.kind = kind
        self.size = size
        self.modified = modified
        self.permissions = permissions
    }

    public var id: RemotePath { path }
}

public enum RemoteFileError: Error, Equatable, Sendable {
    case notFound
    case permissionDenied
    case alreadyExists
    case folderNotEmpty
    case failed(message: String)
}
