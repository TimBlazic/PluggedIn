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

    /// Pairs with a computer and keeps it in the list. If anything fails after pairing, the computer isn't trusted.
    func pair(_ host: Host, expecting fingerprints: Set<HostKeyFingerprint>, password: Secret) async throws {
        await dependencies.sessions.disconnect(host.id)
        try await dependencies.pairing.pair(host, expecting: fingerprints, password: password)
        do {
            // The computer may not be the one the screen password was saved for.
            try await dependencies.credentials.removeCredentials(for: host.id)
            var host = host
            if let machine = try? await dependencies.status.machineKind(of: host) { host.machine = machine }
            try await save(host)
        } catch {
            try? await dependencies.trust.removePins(for: host.id)
            throw error
        }
    }

    /// - Parameter machine: `nil` goes back to the picture setup found.
    func choosePicture(_ machine: MachineKind?, for id: Host.ID) async throws {
        guard var host = hosts.first(where: { $0.id == id }) else { return }
        host.chosenMachine = machine
        try await save(host)
    }

    func isPaired(_ host: Host) async -> Bool {
        (try? await dependencies.trust.isPaired(host.id)) ?? false
    }

    /// The computer that sends the signal to wake another one.
    func wakeHelper(for host: Host) -> Host? {
        hosts.first { $0.id == host.wake?.helper }
    }

    /// Forgets the computer's identity, passwords and commands first. If that fails the computer stays in the list, so
    /// nothing secret is left behind unseen.
    func delete(_ host: Host) async throws {
        await dependencies.sessions.disconnect(host.id)
        try await dependencies.trust.removePins(for: host.id)
        try await dependencies.credentials.removeCredentials(for: host.id)
        try await dependencies.savedCommands.removeCommands(for: host.id)
        try await dependencies.hosts.delete(host.id)
        try await load()
    }
}
