import Foundation
import Observation
import PluggedInCore

/// Shows this Mac to its owner's iPhones and lets in the ones the owner allows.
@MainActor
@Observable
public final class CompanionModel {
    public enum Problem: Equatable, Sendable {
        case notConfirmed
        case noPassword
        case requestGone
        case keyNotSaved
        case keyNotRemoved
        /// Another line has the same key, for example one the owner added options to.
        case keyStillThere
        case notSaved
        case stateUnreadable
    }

    public var problem: Problem?
    /// `nil` until this Mac was checked for the first time.
    public private(set) var report: ComputerReport?
    /// iPhones that wait for an answer.
    public private(set) var waiting: [PairingRequest] = []
    public private(set) var isAnswering = false
    /// False while the Keychain can't be read, for example because the screen is locked.
    public private(set) var isKeychainAvailable = true

    public var phones: [AllowedPhone] { state?.phones ?? [] }
    public var isSharing: Bool { state?.isSharing ?? false }
    public var isReady: Bool { state.flatMap { report?.code(id: $0.computer) } != nil }

    private let inspector: any ComputerInspecting
    private let exchange: any PairingExchange
    private let owner: any OwnerAuthenticating
    private let keys: AuthorizedKeys
    private let file: CompanionStateFile
    /// `nil` if it couldn't be read. Nothing is shared or allowed then.
    private var state: CompanionState?

    public convenience init(
        inspector: any ComputerInspecting,
        exchange: any PairingExchange,
        owner: any OwnerAuthenticating
    ) {
        self.init(
            inspector: inspector,
            exchange: exchange,
            owner: owner,
            keys: AuthorizedKeys(),
            file: CompanionStateFile(
                url: .applicationSupportDirectory.appending(path: "Plugged In/companion.json")
            )
        )
    }

    init(
        inspector: any ComputerInspecting,
        exchange: any PairingExchange,
        owner: any OwnerAuthenticating,
        keys: AuthorizedKeys,
        file: CompanionStateFile
    ) {
        self.inspector = inspector
        self.exchange = exchange
        self.owner = owner
        self.keys = keys
        self.file = file
        state = try? file.load()
        if state == nil { problem = .stateUnreadable }
    }

    /// Keeps looking for requests, and less often for changes on this Mac, until the task is cancelled. iCloud
    /// Keychain doesn't tell apps when something arrives.
    public func run() async {
        while !Task.isCancelled {
            await inspect()
            for _ in 0..<20 {
                await exchangeEntries()
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            }
        }
    }

    /// Checks this Mac again.
    public func inspect() async {
        report = await inspector.report()
        await exchangeEntries()
    }

    public func allow(_ request: PairingRequest) async {
        await answer {
            // Every iPhone needs a confirmation of its own.
            self.owner.lock()
            defer { self.owner.lock() }
            do {
                try await self.owner.authenticate(reason: "let an iPhone control this Mac")
            } catch {
                switch error as? OwnerAuthenticationError {
                case .cancelled: return
                case .unavailable: throw Problem.noPassword
                default: throw Problem.notConfirmed
                }
            }
            guard try await self.exchange.requests().contains(request) else { throw Problem.requestGone }
            try self.letIn(request)
        }
    }

    public func decline(_ request: PairingRequest) async {
        await answer {
            try self.change { $0.declined.insert(request.id) }
        }
    }

    public func remove(_ phone: AllowedPhone) async {
        await answer {
            if let line = phone.addedLine {
                let isStillThere: Bool
                do {
                    try self.keys.remove(line)
                    isStillThere = try phone.key.map(self.keys.contains) ?? false
                } catch {
                    throw Problem.keyNotRemoved
                }
                if isStillThere {
                    // What is left isn't this app's line, so the phone stays in the list like one that was
                    // paired before.
                    try self.change { state in
                        guard let index = state.phones.firstIndex(where: { $0.id == phone.id }) else {
                            return
                        }
                        state.phones[index].addedLine = nil
                    }
                    throw Problem.keyStillThere
                }
            }
            try self.change { $0.phones.removeAll { $0.id == phone.id } }
        }
    }

    /// iPhones that are already allowed keep working when this is off.
    public func setSharing(_ isOn: Bool) async {
        await answer {
            guard let state = self.state else { return }
            if !isOn { try await self.exchange.stopSharing(state.computer) }
            try self.change { $0.isSharing = isOn }
        }
    }

    private func letIn(_ request: PairingRequest) throws {
        let isKnown: Bool
        do { isKnown = try keys.contains(request.key) } catch { throw Problem.keyNotSaved }
        let line = request.key.authorizedKeysLine(deviceName: request.deviceName)
        // Written down before the key is added, so the app always knows which lines are its own.
        try change { state in
            let earlier = state.phones.first { $0.key == request.key }
            state.phones.removeAll { $0.key == request.key }
            state.phones.append(
                AllowedPhone(request, allowedAt: .now, addedLine: isKnown ? earlier?.addedLine : line)
            )
        }
        guard !isKnown else { return }
        do {
            try keys.add(line)
        } catch {
            try change { $0.phones.removeAll { $0.key == request.key } }
            throw Problem.keyNotSaved
        }
    }

    private func answer(_ operation: () async throws -> Void) async {
        guard !isAnswering else { return }
        isAnswering = true
        do {
            try await operation()
        } catch {
            problem = error as? Problem ?? .notSaved
        }
        isAnswering = false
        await exchangeEntries()
    }

    private func change(_ edit: (inout CompanionState) -> Void) throws {
        guard var new = state else { throw Problem.stateUnreadable }
        edit(&new)
        guard new != state else { return }
        try file.save(new)
        state = new
    }

    /// Reads the requests and publishes this Mac with the answers to them.
    private func exchangeEntries() async {
        guard !isAnswering, let computer = state?.computer else { return }
        do {
            let requests = try await exchange.requests().filter { $0.computer == computer }
            guard !isAnswering else { return }
            forgetRemovedKeys()
            // Requests that were withdrawn need no answer anymore.
            try change { $0.declined.formIntersection(requests.map(\.id)) }
            let answers = answers(to: requests)
            waiting = isSharing ? requests.filter { answers[$0.id] == nil } : []
            if isSharing, let report, let code = report.code(id: computer) {
                try await exchange.share(
                    SharedComputer(code: code, machine: report.machine, answers: answers)
                )
            }
            isKeychainAvailable = true
        } catch {
            isKeychainAvailable = false
        }
    }

    private func answers(to requests: [PairingRequest]) -> [PairingRequest.ID: PairingAnswer] {
        guard let state else { return [:] }
        var answers: [PairingRequest.ID: PairingAnswer] = [:]
        for request in requests {
            if state.phones.contains(where: { $0.key == request.key }) {
                answers[request.id] = .allowed
            } else if state.declined.contains(request.id) {
                answers[request.id] = .declined
            }
        }
        return answers
    }

    /// The owner or the setup script's undo may have removed keys without this app.
    private func forgetRemovedKeys() {
        try? change { state in
            state.phones.removeAll { phone in
                guard let key = phone.key else { return true }
                return (try? keys.contains(key)) == false
            }
        }
    }
}

extension CompanionModel.Problem: Error {}
