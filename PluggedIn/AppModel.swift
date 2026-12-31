import Foundation
import Observation
import PluggedInCore
import TerminalFeature

@Observable
final class AppModel {
    let dependencies: AppDependencies
    let watcher: WorkWatcher
    /// The computer whose notification the owner tapped, until its terminal is open.
    var tappedComputer: Host.ID?
    private(set) var hosts: [Host] = []
    /// The owner's Macs, as they last described themselves in iCloud Keychain.
    private(set) var sharedComputers: [SharedComputer] = []
    /// Macs the owner doesn't want to be offered on the home page.
    private(set) var hiddenComputers: Set<SharedComputer.ID>
    @ObservationIgnored private var mayHaveOldRequest = true
    private let defaults: UserDefaults

    init(dependencies: AppDependencies, defaults: UserDefaults = .standard) {
        self.dependencies = dependencies
        watcher = WorkWatcher(connector: dependencies.sessions)
        self.defaults = defaults
        let hidden = defaults.stringArray(forKey: Self.hiddenKey) ?? []
        hiddenComputers = Set(hidden.compactMap(UUID.init))
    }

    private static let hiddenKey = "hiddenComputers"

    /// Macs in iCloud Keychain that aren't in the list yet.
    var foundComputers: [SharedComputer] {
        sharedComputers.filter { computer in !hosts.contains { computer.describes($0) } }
    }

    func load() async throws {
        hosts = try await dependencies.hosts.hosts()
    }

    func save(_ host: Host) async throws {
        try await dependencies.hosts.save(host)
        try await load()
    }

    /// Pairs with a computer and keeps it in the list. If anything fails after pairing, the computer isn't trusted.
    ///
    /// - Parameter password: `nil` if the computer already accepts this iPhone's key.
    func pair(
        _ host: Host,
        expecting fingerprints: Set<HostKeyFingerprint>,
        password: Secret? = nil
    ) async throws {
        await dependencies.sessions.disconnect(host.id)
        if let password {
            try await dependencies.pairing.pair(host, expecting: fingerprints, password: password)
        } else {
            try await dependencies.pairing.pair(host, expecting: fingerprints)
        }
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
        watcher.stopWatching(host)
        await dependencies.sessions.disconnect(host.id)
        try await dependencies.trust.removePins(for: host.id)
        try await dependencies.credentials.removeCredentials(for: host.id)
        try await dependencies.savedCommands.removeCommands(for: host.id)
        try await dependencies.hosts.delete(host.id)
        try await load()
        // It would be offered again right away.
        for computer in sharedComputers where computer.describes(host) { hide(computer) }
    }
}

// MARK: - iCloud Keychain

extension AppModel {
    /// Reads what the owner's Macs say about themselves, and follows the ones that moved to another address.
    ///
    /// Call it only while the app is unlocked, because withdrawing an old request needs this iPhone's key.
    func readSharedComputers() async {
        // The Keychain can't be read while the iPhone is locked. What was found before stays.
        guard let computers = try? await dependencies.exchange.computers() else { return }
        if computers != sharedComputers { sharedComputers = computers }
        for host in hosts {
            guard let computer = computers.first(where: { $0.id == host.sharedComputerID }) else { continue }
            let new = host.following(computer)
            guard new != host else { continue }
            if (new.address, new.port) != (host.address, host.port) {
                await dependencies.sessions.disconnect(host.id)
            }
            try? await save(new)
        }
        await withdrawOldRequest()
    }

    func hide(_ computer: SharedComputer) {
        hiddenComputers.insert(computer.id)
        defaults.set(hiddenComputers.map(\.uuidString).sorted(), forKey: Self.hiddenKey)
    }

    /// Asks a Mac to accept this iPhone and waits until its owner answers there.
    ///
    /// - Parameter asked: Called with the code that the Mac shows too.
    /// - Returns: What the Mac says about itself after it allowed this iPhone.
    func requestAccess(
        to computer: SharedComputer,
        deviceName: String,
        checkingEvery interval: Duration = .seconds(2),
        asked: (String) -> Void
    ) async throws -> SharedComputer {
        let key = try await dependencies.credentials.signingKey().publicKey
        try Task.checkCancellation()
        mayHaveOldRequest = false
        let request = PairingRequest(computer: computer.id, deviceName: deviceName, key: key)
        try await dependencies.exchange.send(request)
        asked(key.checkCode)
        do {
            let answered = try await answer(to: request, checkingEvery: interval)
            try? await dependencies.exchange.withdrawRequest(of: key)
            return answered
        } catch {
            try? await dependencies.exchange.withdrawRequest(of: key)
            throw error
        }
    }

    private func answer(
        to request: PairingRequest,
        checkingEvery interval: Duration
    ) async throws -> SharedComputer {
        while true {
            // Reading fails for a moment when the iPhone gets locked, which is no reason to give up.
            let computers = (try? await dependencies.exchange.computers()) ?? []
            if let computer = computers.first(where: { $0.id == request.computer }) {
                switch computer.answers[request.id] {
                case .allowed: return computer
                case .declined: throw PairingDeclinedError()
                case nil: break
                }
            }
            try await Task.sleep(for: interval)
        }
    }

    /// A Mac would keep asking about a request that was left behind when the app was closed.
    private func withdrawOldRequest() async {
        guard mayHaveOldRequest, let requests = try? await dependencies.exchange.requests() else { return }
        if !requests.isEmpty {
            guard let key = try? await dependencies.credentials.signingKey().publicKey, mayHaveOldRequest
            else { return }
            try? await dependencies.exchange.withdrawRequest(of: key)
        }
        mayHaveOldRequest = false
    }
}

/// The owner chose "Don't allow" on the Mac.
struct PairingDeclinedError: Error {}

extension SharedComputer {
    /// Whether this is a computer that is already in the list, perhaps added with a QR code.
    func describes(_ host: Host) -> Bool {
        host.sharedComputerID == id || code.host.hasSameLogin(as: host)
    }
}

extension Host {
    func hasSameLogin(as other: Host) -> Bool {
        address == other.address && port == other.port && username == other.username
    }
}
