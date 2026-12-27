import Foundation
import Observation
import PluggedInCore

@MainActor
@Observable
final class PowerModel {
    struct Confirmation: Equatable {
        let action: PowerAction
        let message: String
    }

    var confirmation: Confirmation?
    var needsPassword: PowerAction?
    var notice: Problem?
    private(set) var isWorking = false
    /// What happened to the last action.
    private(set) var outcome: String?
    private let runner: HostRunner

    init(runner: HostRunner) {
        self.runner = runner
    }

    var hostName: String { runner.host.name }

    /// Prepares the confirmation. Before a restart this checks whether the disk will wait for a password.
    func ask(for action: PowerAction) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        outcome = nil
        do {
            let warning = try await diskLockWarning(for: action)
            confirmation = Confirmation(
                action: action,
                message: [consequence(of: action), warning].compactMap(\.self).joined(separator: "\n\n")
            )
        } catch {
            notice = Problem(error, on: hostName)
        }
    }

    func perform(_ action: PowerAction, password: Secret? = nil) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        let privilege =
            password.map { .administrator(password: $0) } ?? runner.system.initialPrivilege(for: action)
        do {
            let session = try await runner.connector.connect(to: runner.host)
            let result: CommandResult
            do {
                result = try await session.run(runner.system.powerCommand(for: action, as: privilege))
            } catch HostConnectionError.closed where action.endsConnection,
                HostConnectionError.timedOut where action.endsConnection
            {
                outcome = """
                    The connection ended before \(hostName) confirmed, which is normal. \
                    Check in a minute that it did what you asked.
                    """
                return
            }
            if case .administratorWithoutPassword = privilege, !result.has(.started),
                !result.has(.noAdministratorTool), !result.has(.done)
            {
                needsPassword = action
                return
            }
            outcome = try describe(result, of: action)
        } catch {
            notice = Problem(error, on: hostName)
        }
    }

    private func describe(_ result: CommandResult, of action: PowerAction) throws(ManageError) -> String {
        if result.has(.done) {
            return switch action {
            case .lock: "\(hostName) is locked."
            case .sleep: "\(hostName) is going to sleep."
            case .restart: "\(hostName) is restarting."
            case .shutDown: "\(hostName) is shutting down."
            }
        }
        if result.has(.requested) {
            return "Plugged In asked \(hostName) to lock, but it doesn't say whether it did."
        }
        if result.has(.noSession) {
            throw .failed("Nobody is using the desktop, so there is nothing to lock.")
        }
        if result.has(.noPassword) {
            throw .failed(
                """
                This Mac doesn't ask for a password as soon as its display turns off, so it can't be locked from \
                here. You can change that in its Lock Screen settings.
                """
            )
        }
        if result.has(.denied) {
            throw .failed("Your account on \(hostName) isn't allowed to do this.")
        }
        if result.has(.unsupported), action == .sleep {
            throw .failed("\(hostName) can't be put to sleep from here.")
        }
        throw AdministratorFailure.error(for: result)
    }

    private func consequence(of action: PowerAction) -> String {
        switch action {
        case .lock:
            runner.host.platform == .macOS
                ? "Turns the display off and asks for the password. Programs keep running."
                : "The desktop asks for the password. Programs keep running."
        case .sleep: "You can't reach it until it wakes."
        case .restart: "Every program closes, and unsaved work is lost."
        case .shutDown:
            "Every program closes, and unsaved work is lost. Someone may have to turn it on by hand."
        }
    }

    /// An encrypted Mac starts Tailscale only after someone unlocks its disk, so until then the app can't
    /// reach it.
    private func diskLockWarning(for action: PowerAction) async throws -> String? {
        guard action == .restart || action == .shutDown, let command = runner.system.diskLockCommand else {
            return nil
        }
        let result = try await runner.run(command)
        let lines = result.lines
        if lines.contains("filevault false") { return nil }

        let start =
            lines.contains("filevault true")
            ? "FileVault is on. After it starts, this Mac waits for a password"
            : "Plugged In couldn't check FileVault. If it's on, this Mac waits for a password after it starts"
        let major = lines.lazy.compactMap { $0.value(after: "version ") }.first?
            .split(separator: ".").first.flatMap { Int($0) }
        let remedy =
            (major ?? 0) >= 26
            ? "Someone has to type it at the Mac, or unlock it over SSH from the same network."
            : "Someone has to type it at the Mac."
        return "\(start), and you can't reach it from here until then. \(remedy)"
    }
}
