import PluggedInCore

/// Why the screen isn't showing, in words for the owner.
enum ScreenFailure: Equatable {
    case unknownHost(HostKeyFingerprint)
    case keyChanged(HostKeyFingerprint)
    case unreachable
    case loginRefused
    case tunnelRefused
    case unsupported
    case connectionLost
    case failed

    init(_ error: any Error) {
        self =
            switch error {
            case HostTrustError.unknownHost(let presented): .unknownHost(presented)
            case HostTrustError.keyChanged(let presented): .keyChanged(presented)
            case HostConnectionError.unreachable, HostConnectionError.timedOut: .unreachable
            case HostConnectionError.authenticationFailed: .loginRefused
            case HostConnectionError.channelRefused: .tunnelRefused
            case HostConnectionError.closed, ScreenError.connectionLost: .connectionLost
            case ScreenError.unsupported: .unsupported
            default: .failed
            }
    }

    var title: String {
        switch self {
        case .unknownHost: "This computer isn't paired"
        case .keyChanged: "The computer's identity changed"
        case .unreachable: "Can't reach the computer"
        case .loginRefused: "The computer refused this phone"
        case .tunnelRefused: "Screen sharing isn't available"
        case .unsupported: "This screen can't be shown"
        case .connectionLost: "Connection lost"
        case .failed: "Couldn't connect"
        }
    }

    var message: String {
        switch self {
        case .unknownHost:
            "Pair with it first, so Plugged In can recognize it. Nothing was sent to it."
        case .keyChanged:
            """
            It may have been reinstalled, or something else may be answering in its place. Plugged In stopped \
            before sending anything. If you know why it changed, pair the computer again.
            """
        case .unreachable: "Check that it's awake and that both devices are online."
        case .loginRefused: "This phone's key isn't accepted anymore. Pair the computer again."
        case .tunnelRefused:
            "Check that screen sharing is on, that the port is right and that SSH allows port forwarding."
        case .unsupported: "The computer uses a login or a screen size that Plugged In doesn't support."
        case .connectionLost: "The computer or the network ended the connection."
        case .failed: "Something went wrong. Try again."
        }
    }

    var symbol: String {
        switch self {
        case .unknownHost, .keyChanged: "exclamationmark.shield"
        case .unreachable, .connectionLost: "wifi.slash"
        case .loginRefused: "key.slash"
        case .tunnelRefused, .unsupported, .failed: "display.trianglebadge.exclamationmark"
        }
    }

    /// The fingerprint the computer showed, for comparing it with the one on the computer.
    var presentedFingerprint: HostKeyFingerprint? {
        switch self {
        case .unknownHost(let fingerprint), .keyChanged(let fingerprint): fingerprint
        default: nil
        }
    }

    /// Trying again can't help while the computer's identity is in doubt.
    var canReconnect: Bool { presentedFingerprint == nil }
}
