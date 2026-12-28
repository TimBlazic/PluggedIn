import PluggedInCore

/// Why pairing stopped, in words for the owner.
enum PairingProblem: Equatable {
    case notACode
    case newerCode
    case unreachable
    case loginRefused
    case differentIdentity
    case keyNotSaved
    case declined
    case notUnlocked
    case noPasscode
    case unknown

    init(_ error: any Error) {
        switch error {
        case PairingCodeError.unsupportedVersion: self = .newerCode
        case is PairingCodeError: self = .notACode
        case HostConnectionError.unreachable, HostConnectionError.timedOut: self = .unreachable
        case HostConnectionError.authenticationFailed: self = .loginRefused
        case is HostTrustError: self = .differentIdentity
        case is RemoteFileError: self = .keyNotSaved
        case is PairingDeclinedError: self = .declined
        case OwnerAuthenticationError.unavailable: self = .noPasscode
        case is OwnerAuthenticationError: self = .notUnlocked
        default: self = .unknown
        }
    }

    var title: String {
        switch self {
        case .notACode: "This isn't a pairing code"
        case .newerCode: "This code is too new"
        case .unreachable: "Can't reach the computer"
        case .loginRefused: "The login didn't work"
        case .differentIdentity: "This may be a different computer"
        case .keyNotSaved: "The computer didn't save the key"
        case .declined: "The Mac didn't allow it"
        case .notUnlocked: "Couldn't confirm it's you"
        case .noPasscode: "This iPhone has no passcode"
        case .unknown: "Pairing didn't work"
        }
    }

    var message: String {
        switch self {
        case .notACode: "Scan the code that the setup script shows on the computer."
        case .newerCode: "Update Plugged In, then scan it again."
        case .unreachable:
            "Check that it's on, that remote login is on, and that Tailscale is connected on both devices."
        case .loginRefused:
            "Check the user name and password. Use the account's password, not a PIN."
        case .differentIdentity:
            "Its identity doesn't match, so nothing was sent to it. Run the setup script on the computer again and scan the new code."
        case .keyNotSaved: "Check that the account can change files in its own folder, then try again."
        case .declined: "Someone chose \"Don't allow\" on the Mac. Add it again to ask once more."
        case .notUnlocked: "Pairing needs Face ID or your passcode."
        case .noPasscode: "Set a passcode in Settings to protect your computers."
        case .unknown: "Something went wrong. Try again."
        }
    }
}
