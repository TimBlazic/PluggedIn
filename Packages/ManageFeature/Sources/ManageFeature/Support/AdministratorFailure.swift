import PluggedInCore

/// Explains why a command didn't get to run as administrator, or failed once it did.
enum AdministratorFailure {
    static func error(for result: CommandResult) -> ManageError {
        if result.has(.noAdministratorTool) {
            return .failed("This computer has no sudo command, so Plugged In can't act as administrator.")
        }
        if result.has(.unsupported) {
            return .failed("This computer doesn't support that over SSH.")
        }
        if result.has(.started) {
            return result.shortError.map { .failed($0) } ?? .unexpectedOutput
        }
        let error = result.errorText
        if error.contains("not in the sudoers") || error.contains("not allowed")
            || error.contains("may not run sudo")
        {
            return .failed("Your account isn't an administrator of this computer.")
        }
        if error.contains("incorrect password") || error.contains("try again")
            || error.contains("Authentication failed") || error.contains("no password was provided")
        {
            return .failed("The computer didn't accept that password.")
        }
        return result.shortError.map { .failed($0) } ?? .unexpectedOutput
    }
}
