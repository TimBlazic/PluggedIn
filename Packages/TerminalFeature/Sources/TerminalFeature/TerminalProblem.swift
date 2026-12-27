import PluggedInCore

/// Why there is no terminal, in words for the owner.
enum TerminalProblem: Equatable {
    case notPaired(HostKeyFingerprint)
    case identityChanged(HostKeyFingerprint)
    case unreachable
    case timedOut
    case keyRefused
    case shellRefused
    case connectionLost
    case unlockCancelled
    case unlockFailed
    case noPasscode
    case notAvailable
    case unknown

    init(_ error: any Error) {
        switch error {
        case HostTrustError.unknownHost(let fingerprint): self = .notPaired(fingerprint)
        case HostTrustError.keyChanged(let fingerprint): self = .identityChanged(fingerprint)
        case HostConnectionError.unreachable: self = .unreachable
        case HostConnectionError.timedOut: self = .timedOut
        case HostConnectionError.authenticationFailed: self = .keyRefused
        case HostConnectionError.channelRefused: self = .shellRefused
        case HostConnectionError.closed: self = .connectionLost
        case OwnerAuthenticationError.cancelled: self = .unlockCancelled
        case OwnerAuthenticationError.failed: self = .unlockFailed
        case OwnerAuthenticationError.unavailable: self = .noPasscode
        case is NotAvailableError: self = .notAvailable
        default: self = .unknown
        }
    }

    /// Whether the same attempt may work a moment later without the owner doing anything.
    var isTemporary: Bool {
        switch self {
        case .unreachable, .timedOut, .connectionLost: true
        case .notPaired, .identityChanged, .keyRefused, .shellRefused, .unlockCancelled, .unlockFailed,
            .noPasscode, .notAvailable, .unknown:
            false
        }
    }

    var canTryAgain: Bool { !isAboutIdentity && self != .notAvailable }

    var isAboutIdentity: Bool { fingerprint != nil }

    /// The identity the computer showed, so the owner can compare it with the one on the computer.
    var fingerprint: HostKeyFingerprint? {
        switch self {
        case .notPaired(let fingerprint), .identityChanged(let fingerprint): fingerprint
        default: nil
        }
    }

    func title(for name: String) -> String {
        switch self {
        case .notPaired: "\(name) isn't paired"
        case .identityChanged: "\(name) has a different identity"
        case .unreachable: "Can't reach \(name)"
        case .timedOut: "\(name) didn't answer"
        case .keyRefused: "\(name) didn't accept this iPhone"
        case .shellRefused: "\(name) didn't open a terminal"
        case .connectionLost: "Connection lost"
        case .unlockCancelled: "Not unlocked"
        case .unlockFailed: "Couldn't confirm it's you"
        case .noPasscode: "This iPhone has no passcode"
        case .notAvailable: "The terminal isn't ready yet"
        case .unknown: "Couldn't open the terminal"
        }
    }

    var message: String {
        switch self {
        case .notPaired:
            "This iPhone doesn't know the computer's identity, so it stopped before logging in. Pair the computer to connect."
        case .identityChanged:
            """
            The identity doesn't match the one you paired, so this iPhone stopped before logging in. Another \
            computer may be answering in its place, or the system was reinstalled.

            If you know why it changed, delete the computer in the app and pair it again.
            """
        case .unreachable, .timedOut:
            "Check that the computer is on and that Tailscale is connected on both devices."
        case .keyRefused: "Its login key may have been removed from the computer. Pair the computer again."
        case .shellRefused: "Check that the account is allowed to log in over SSH."
        case .connectionLost: "The shell on the computer may have closed."
        case .unlockCancelled: "Connecting needs Face ID or your passcode."
        case .unlockFailed: "Try Face ID or your passcode again."
        case .noPasscode: "Set a passcode in Settings to protect your computers."
        case .notAvailable: "This version of the app can't connect yet."
        case .unknown: "Something went wrong. Try again."
        }
    }
}
