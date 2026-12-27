import Observation
import PluggedInCore

/// Keeps the app closed until its owner confirms with Face ID or the passcode.
@MainActor
@Observable
public final class AppLock {
    public enum State: Equatable, Sendable {
        case locked
        case unlocking
        case unlocked
    }

    public private(set) var state = State.locked
    /// Why the last attempt didn't work. While it's set, the owner has to ask to try again.
    public private(set) var failure: OwnerAuthenticationError?
    /// Stays true after the first unlock, so the app can keep its screens in place behind the lock.
    public private(set) var hasBeenUnlocked = false

    private let owner: any OwnerAuthenticating
    private var lockCount = 0

    public init(owner: any OwnerAuthenticating) {
        self.owner = owner
    }

    public func unlock() async {
        guard state == .locked else { return }
        state = .unlocking
        failure = nil
        let attempt = lockCount
        var result: OwnerAuthenticationError?
        do {
            try await owner.authenticate(reason: "Unlock Plugged In")
        } catch {
            result = error as? OwnerAuthenticationError ?? .failed
        }
        // The app may have been locked again while the prompt was open.
        guard attempt == lockCount else { return }
        failure = result
        state = result == nil ? .unlocked : .locked
        if state == .unlocked { hasBeenUnlocked = true }
    }

    public func lock() {
        lockCount += 1
        state = .locked
        failure = nil
        owner.lock()
    }
}
