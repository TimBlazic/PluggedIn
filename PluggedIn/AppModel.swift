import Observation
import PluggedInCore

@Observable
final class AppModel {
    let dependencies: AppDependencies
    private(set) var hosts: [Host] = []

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    func load() async throws {
        hosts = try await dependencies.hosts.hosts()
    }

    func save(_ host: Host) async throws {
        try await dependencies.hosts.save(host)
        try await load()
    }

    /// Forgets the computer's identity and passwords first. If that fails the computer stays in the list, so
    /// nothing secret is left behind unseen.
    func delete(_ host: Host) async throws {
        await dependencies.sessions.disconnect(host.id)
        try await dependencies.trust.removePins(for: host.id)
        try await dependencies.credentials.removeCredentials(for: host.id)
        try await dependencies.hosts.delete(host.id)
        try await load()
    }
}
