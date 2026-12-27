import Foundation
import PluggedInCore

/// Keeps the owner's scripts in one file that iOS encrypts while the device is locked. Backups leave it out,
/// because a script may hold a password.
public actor SavedCommandStore {
    /// The app's own file. Use one store for each file, so that two can't overwrite each other's changes.
    public static let shared = SavedCommandStore(
        fileURL: .applicationSupportDirectory.appending(path: "commands.json")
    )

    private struct Document: Codable {
        var version = 1
        var commands: [SavedCommand]
    }

    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
        // Older versions of the app saved the file without this mark.
        try? Self.excludeFromBackups(fileURL)
    }

    /// Forgets every script of a computer. Call it when the owner deletes the computer.
    public func removeCommands(for host: Host.ID) throws {
        let commands = try all()
        let kept = commands.filter { $0.hostID != host }
        if kept.count != commands.count { try write(kept) }
    }

    func commands(for host: Host.ID) throws -> [SavedCommand] {
        try all().filter { $0.hostID == host }
    }

    func save(_ command: SavedCommand) throws {
        var commands = try all()
        if let index = commands.firstIndex(where: { $0.id == command.id }) {
            commands[index] = command
        } else {
            commands.append(command)
        }
        try write(commands)
    }

    func delete(_ id: SavedCommand.ID) throws {
        try write(all().filter { $0.id != id })
    }

    /// Throws for a damaged file instead of starting over, which would erase the owner's scripts.
    private func all() throws -> [SavedCommand] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try JSONDecoder().decode(Document.self, from: data).commands
    }

    private func write(_ commands: [SavedCommand]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(Document(commands: commands))
            .write(to: fileURL, options: [.atomic, .completeFileProtection])
        // Every write makes a new file, which starts without this mark.
        try Self.excludeFromBackups(fileURL)
    }

    private static func excludeFromBackups(_ file: URL) throws {
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }
}
