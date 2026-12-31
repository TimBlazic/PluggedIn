import Foundation
import PluggedInCore

/// What differs between Mac, Windows and Linux: the commands, and how to read what they print.
///
/// Actions answer with a ``Reply`` word, so that success is never guessed from silence.
protocol SystemAdapter: Sendable {
    var healthCommand: RemoteCommand { get }
    func health(from result: CommandResult) throws -> HealthReading

    var machineCommand: RemoteCommand { get }
    func machineKind(from result: CommandResult) -> MachineKind?

    var processListCommand: RemoteCommand { get }
    func processes(from result: CommandResult) throws -> [RemoteProcess]
    /// False when the system has no way to ask a program to quit over SSH, only to end it.
    var canAskToQuit: Bool { get }
    /// Ends the process only if it is still the one that was listed.
    func endCommand(for process: RemoteProcess, force: Bool, as privilege: Privilege) -> RemoteCommand

    func powerCommand(for action: PowerAction, as privilege: Privilege) -> RemoteCommand
    /// The privilege to try first.
    func initialPrivilege(for action: PowerAction) -> Privilege
    /// Checks whether the computer waits for a password before it starts. `nil` if it never does.
    var diskLockCommand: RemoteCommand? { get }

    /// Broadcasts a wake signal on every network this computer is on.
    func wakeCommand(for address: MACAddress) -> RemoteCommand

    func thumbnailCommand(for file: RemotePath, pixels: Int) -> RemoteCommand?

    /// `nil` when the system keeps the desktop's clipboard out of reach of SSH, as Windows does.
    var clipboard: ClipboardCommands? { get }
}

extension SystemAdapter {
    var clipboard: ClipboardCommands? { nil }
}

extension HostPlatform {
    var adapter: any SystemAdapter {
        switch self {
        case .macOS: MacAdapter()
        case .windows: WindowsAdapter()
        case .linux: LinuxAdapter()
        }
    }
}

/// Whose rights a command runs with.
enum Privilege {
    case account
    /// The administrator's, if the computer grants them without a password.
    case administratorWithoutPassword
    case administrator(password: Secret)
}

/// The words the app's own scripts print, one per line.
enum Reply: String, CaseIterable {
    case done
    /// The administrator's rights were granted and the command began.
    case started
    /// The computer accepted a lock request but doesn't report being locked.
    case requested
    case gone
    case changed
    case denied
    case noAdministratorTool = "no-admin-tool"
    case noSession = "no-session"
    case noPassword = "no-password"
    case unsupported

    var line: String { "pluggedin:\(rawValue)" }
}

extension CommandResult {
    func has(_ reply: Reply) -> Bool {
        lines.contains { $0 == reply.line }
    }

    var lines: [Substring] {
        outputText.split(whereSeparator: \.isNewline)
    }

    /// The first line of an error, or `nil` if there was none.
    var shortError: String? {
        let text = DisplayText.block(PowerShellErrors.plainText(errorText))
        return text.split(separator: "\n").first.map { DisplayText.line(String($0)) }
    }
}

extension RemoteCommand {
    init(script: String, standardInput: Secret? = nil, timeout: Duration = .seconds(30)) {
        self.init(.script(script), standardInput: standardInput, timeout: timeout)
    }
}
