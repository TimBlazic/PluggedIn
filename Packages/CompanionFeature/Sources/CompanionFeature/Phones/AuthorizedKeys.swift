import Foundation
import PluggedInCore

/// The keys that may log in to this account. Only whole lines are added or removed, and all others stay as they
/// are, byte for byte.
struct AuthorizedKeys: Sendable {
    private let folder: URL
    private var file: URL { folder.appending(path: "authorized_keys") }

    init(folder: URL = .homeDirectory.appending(path: ".ssh")) {
        self.folder = folder
    }

    func contains(_ key: DevicePublicKey) throws -> Bool {
        let pattern = try NSRegularExpression(pattern: key.authorizedKeyPattern)
        return try lines().contains { line in
            let text = String(decoding: line, as: UTF8.self)
            return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    /// Appends the line, so another program that writes to the file at the same time loses nothing.
    func add(_ line: String) throws {
        let files = FileManager.default
        if !files.fileExists(atPath: folder.path) {
            try files.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let content = try content()
        let start = content.isEmpty || content.last == Self.newline ? "" : "\n"

        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: Data((start + line + "\n").utf8))
        try handle.close()
        try keepOthersFromWriting(to: folder)
        try keepOthersFromWriting(to: file)
    }

    func remove(_ line: String) throws {
        let lines = try lines()
        let rest = lines.filter { $0 != Data(line.utf8) }
        guard rest.count < lines.count else { return }
        // Replacing a link would cut it off from the file it leads to.
        let target = file.resolvingSymlinksInPath()
        let permissions = try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
        try Data(rest.joined(separator: [Self.newline])).write(to: target, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions ?? 0o600],
            ofItemAtPath: target.path
        )
    }

    private static let newline = UInt8(ascii: "\n")

    private func lines() throws -> [Data] {
        try content().split(separator: Self.newline, omittingEmptySubsequences: false).map { Data($0) }
    }

    private func content() throws -> Data {
        do {
            return try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Data()
        }
    }

    /// SSH ignores the file if others could change it or its folder.
    private func keepOthersFromWriting(to url: URL) throws {
        let path = url.resolvingSymlinksInPath().path
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        guard let permissions = attributes[.posixPermissions] as? Int, permissions & 0o022 != 0 else {
            return
        }
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions & ~0o022],
            ofItemAtPath: path
        )
    }
}
