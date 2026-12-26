/// Gives every feature the same connection to a computer, so opening the terminal and then the screen asks
/// for Face ID once.
public actor SessionPool: HostConnecting {
    private struct Entry {
        let host: Host
        let attempt: Task<any HostSession, any Error>
    }

    private let connector: any HostConnecting
    private var entries: [Host.ID: Entry] = [:]

    public init(connector: any HostConnecting) {
        self.connector = connector
    }

    /// Returns the open session, joins a connection attempt in progress, or starts one.
    ///
    /// Changing the host's details, such as its address, replaces the session.
    public func connect(to host: Host) async throws -> any HostSession {
        if let entry = entries[host.id] {
            if entry.host == host {
                return try await entry.attempt.value
            }
            entries[host.id] = nil
            Self.end(entry)
        }

        let attempt = Task { [connector] in try await connector.connect(to: host) }
        entries[host.id] = Entry(host: host, attempt: attempt)
        do {
            let session = try await attempt.value
            Task {
                await session.waitUntilClosed()
                self.forget(attempt, for: host.id)
            }
            return session
        } catch {
            forget(attempt, for: host.id)
            throw error
        }
    }

    public func disconnect(_ id: Host.ID) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        Self.end(entry)
    }

    public func disconnectAll() {
        let ended = entries.values
        entries = [:]
        ended.forEach(Self.end)
    }

    /// Removes an entry only if it still belongs to this attempt, because a newer one may have replaced it.
    private func forget(_ attempt: Task<any HostSession, any Error>, for id: Host.ID) {
        if entries[id]?.attempt == attempt {
            entries[id] = nil
        }
    }

    private static func end(_ entry: Entry) {
        entry.attempt.cancel()
        Task {
            try? await entry.attempt.value.close()
        }
    }
}
