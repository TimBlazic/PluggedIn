import Observation
import PluggedInCore

/// Leads from a pairing code or a typed address to a paired computer.
@Observable
final class PairingModel {
    enum Step: Hashable {
        case scan
        case type
        case compare(Host, HostKeyFingerprint)
        case password(Host, Set<HostKeyFingerprint>)
        case done(Host)
    }

    var path: [Step] = []
    var problem: PairingProblem?
    private(set) var isWorking = false

    private let app: AppModel
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
    }

    func scanned(_ text: String) {
        guard path.last == .scan, problem == nil else { return }
        do {
            let code = try PairingCode(scanned: text)
            path.append(.password(recognized(code.host), code.fingerprints))
        } catch {
            problem = PairingProblem(error)
        }
    }

    /// Reads the identity of a computer whose address was typed, for the owner to compare.
    func check(_ host: Host) {
        start {
            let key = try await self.app.dependencies.pairing.hostKey(of: host)
            try Task.checkCancellation()
            self.path.append(.compare(host, key.fingerprint))
        }
    }

    func confirm(_ fingerprint: HostKeyFingerprint, of host: Host) {
        path.append(.password(host, [fingerprint]))
    }

    func reject() {
        path = []
        problem = .differentIdentity
    }

    func pair(_ host: Host, expecting fingerprints: Set<HostKeyFingerprint>, password: Secret) {
        start {
            try await self.app.pair(host, expecting: fingerprints, password: password)
            try Task.checkCancellation()
            self.path = [.done(host)]
        }
    }

    func cancel() {
        work?.cancel()
    }

    /// A computer that is already in the list is paired again instead of being added twice.
    private func recognized(_ host: Host) -> Host {
        guard
            let known = app.hosts.first(where: {
                $0.address == host.address && $0.port == host.port && $0.username == host.username
            })
        else { return host }
        var wake = host.wake ?? known.wake
        wake?.helper = known.wake?.helper
        return Host(
            id: known.id,
            name: known.name,
            address: host.address,
            port: host.port,
            username: host.username,
            platform: host.platform,
            machine: host.platform == known.platform ? known.machine : nil,
            chosenMachine: known.chosenMachine,
            screen: host.screen ?? known.screen,
            wake: wake
        )
    }

    private func start(_ operation: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        work = Task {
            defer { isWorking = false }
            do {
                try await operation()
            } catch {
                if !Task.isCancelled { problem = PairingProblem(error) }
            }
        }
    }
}
