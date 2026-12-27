import PluggedInCore

/// Why a VNC connection ended, before it is reduced to what the owner needs to know.
enum RFBError: Error, Equatable {
    /// The computer sent something that breaks the protocol or our limits.
    case malformed
    case unsupported
    case loginRejected
    case disconnected
    case timedOut

    var screenError: ScreenError {
        switch self {
        case .malformed, .disconnected, .timedOut: .connectionLost
        case .unsupported: .unsupported
        case .loginRejected: .authenticationFailed
        }
    }
}
