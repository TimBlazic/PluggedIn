import Foundation

public protocol HostRepository: Sendable {
    func hosts() async throws -> [Host]
    /// Adds the host, or replaces the one with the same ``Host/id``.
    func save(_ host: Host) async throws
    func delete(_ id: Host.ID) async throws
}

/// Keeps the list of computers in one JSON file that iOS encrypts while the device is locked.
public actor FileHostRepository: HostRepository {
    private struct Document: Codable {
        var version = 1
        var hosts: [Host]
    }

    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func hosts() throws -> [Host] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try JSONDecoder().decode(Document.self, from: data).hosts
    }

    public func save(_ host: Host) throws {
        var hosts = try hosts()
        if let index = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[index] = host
        } else {
            hosts.append(host)
        }
        try write(hosts)
    }

    public func delete(_ id: Host.ID) throws {
        try write(hosts().filter { $0.id != id })
    }

    private func write(_ hosts: [Host]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
            options.insert(.completeFileProtection)
        #endif
        try JSONEncoder().encode(Document(hosts: hosts)).write(to: fileURL, options: options)
    }
}
