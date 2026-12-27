import LocalAuthentication
import PluggedInCore
import Synchronization

/// Asks for Face ID or the passcode, and shares one confirmation between everything that needs it until
/// ``lock()`` is called.
public final class DeviceOwnerAuthenticator: OwnerAuthenticating {
    typealias Evaluation = @Sendable (OwnerContext, String) async throws -> Void

    /// Covers both a prompt on screen and one that succeeded.
    private struct Confirmation {
        let context: OwnerContext
        let result: Task<Void, any Error>
    }

    private let evaluate: Evaluation
    private let current = Mutex<Confirmation?>(nil)

    public convenience init() {
        self.init { context, reason in
            try await context.system.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        }
    }

    init(evaluate: @escaping Evaluation) {
        self.evaluate = evaluate
    }

    public func authenticate(reason: String) async throws {
        _ = try await confirmedContext(reason: reason)
    }

    public func lock() {
        let ended = current.withLock { current in
            defer { current = nil }
            return current
        }
        ended?.context.system.invalidate()
        ended?.result.cancel()
    }

    /// Returns a context that opens the Keychain and the Secure Enclave without asking again.
    func confirmedContext(reason: String) async throws(OwnerAuthenticationError) -> OwnerContext {
        let confirmation = current.withLock { current in
            if let current { return current }
            let context = OwnerContext()
            let new = Confirmation(
                context: context,
                result: Task { [evaluate] in try await evaluate(context, reason) }
            )
            current = new
            return new
        }
        do {
            try await confirmation.result.value
        } catch {
            forget(confirmation)
            throw OwnerAuthenticationError(error)
        }
        guard isCurrent(confirmation) else { throw .cancelled }
        return confirmation.context
    }

    private func isCurrent(_ confirmation: Confirmation) -> Bool {
        current.withLock { $0?.context === confirmation.context }
    }

    private func forget(_ confirmation: Confirmation) {
        current.withLock { current in
            if current?.context === confirmation.context { current = nil }
        }
    }
}

/// Carries a system context between tasks.
///
/// `LAContext` isn't marked `Sendable`, but it's only configured before it is shared. After that it is
/// evaluated, read and invalidated, which it hands to a system process.
final class OwnerContext: @unchecked Sendable {
    let system = LAContext()
}

extension OwnerAuthenticationError {
    init(_ error: any Error) {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel, .invalidContext: self = .cancelled
        case .passcodeNotSet: self = .unavailable
        default: self = error is CancellationError ? .cancelled : .failed
        }
    }
}
