import PluggedInCore

enum ManageError: Error, Equatable {
    /// The computer answered, but not in a form the app understands.
    case unexpectedOutput
    /// A sentence for the owner.
    case failed(String)
}

/// An error in words the owner can act on.
public struct Problem: Equatable, Sendable {
    public internal(set) var title: String
    public internal(set) var message: String
    /// False when trying again can't help, because the computer has to be paired first.
    var canRetry = true

    /// Returns `nil` for a cancelled task, which isn't a problem.
    public init?(_ error: any Error, on hostName: String) {
        title = "Something went wrong"
        switch error {
        case is CancellationError:
            return nil
        case let error as HostTrustError:
            self = Self(error, on: hostName)
        case let error as HostConnectionError:
            self = Self(error, on: hostName)
        case let error as RemoteFileError:
            self = Self(error)
        case let error as CommandEncodingError:
            title = "This can't be sent"
            switch error {
            case .tooLong:
                message = "The command is too long for \(hostName). Save it there as a file and run that."
            case .unsupportedArgument: message = "It contains characters \(hostName) can't receive safely."
            }
        case ManageError.unexpectedOutput:
            message = "\(hostName) answered in a way Plugged In doesn't understand."
        case ManageError.failed(let text):
            message = text
        case is NotAvailableError:
            title = "Not ready yet"
            message = "This version of Plugged In can't do this yet."
        default:
            message = "Plugged In couldn't finish this. Try again."
        }
    }

    private init(_ error: HostTrustError, on hostName: String) {
        canRetry = false
        switch error {
        case .unknownHost:
            title = "This computer isn't paired"
            message =
                "Plugged In doesn't know the identity of \(hostName), so it didn't connect. Pair it first."
        case .keyChanged:
            title = "This computer's identity changed"
            message = """
                \(hostName) isn't showing the identity you paired, so Plugged In stopped before sending anything. \
                Another computer may be answering in its place. If you reinstalled the system, pair it again.
                """
        }
    }

    private init(_ error: HostConnectionError, on hostName: String) {
        title = "Can't connect"
        switch error {
        case .unreachable:
            message = "\(hostName) can't be reached. Check that it's awake and that Tailscale is on."
        case .timedOut:
            message = "\(hostName) took too long to answer."
        case .authenticationFailed:
            message = "\(hostName) didn't accept this phone's key. Pair it again."
        case .channelRefused:
            message = "\(hostName) doesn't allow this over SSH."
        case .outputTooLarge:
            title = "Too much output"
            message = "\(hostName) sent more than Plugged In can show."
        case .closed:
            message = "The connection to \(hostName) ended."
        }
    }

    private init(_ error: RemoteFileError) {
        title = "Couldn't finish"
        switch error {
        case .notFound: message = "It isn't there anymore."
        case .permissionDenied: message = "Your account on the computer isn't allowed to do this."
        case .alreadyExists: message = "Something with this name already exists there."
        case .folderNotEmpty: message = "The folder isn't empty. Delete what's inside first."
        case .failed(let text): message = DisplayText.line(text)
        }
    }
}
