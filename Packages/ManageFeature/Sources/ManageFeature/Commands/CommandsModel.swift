import Foundation
import Observation
import PluggedInCore

@MainActor
@Observable
final class CommandsModel {
    struct Run: Identifiable {
        enum State: Equatable {
            case running
            case finished(output: String, exitStatus: Int?, isCut: Bool)
            case failed(Problem)
            case stopped
        }

        let id = UUID()
        let command: SavedCommand
        var state = State.running
    }

    static let timeout = Duration.seconds(120)
    private static let shownCharacters = 20_000

    var pending: SavedCommand?
    var notice: Problem?
    private(set) var commands: [SavedCommand] = []
    private(set) var run: Run?
    private var task: Task<Void, Never>?
    private let runner: HostRunner
    private let store: SavedCommandStore

    init(runner: HostRunner, store: SavedCommandStore) {
        self.runner = runner
        self.store = store
    }

    var hostID: Host.ID { runner.host.id }
    var hostName: String { runner.host.name }

    func load() async {
        await change("Couldn't read your commands") {}
    }

    @discardableResult
    func save(_ command: SavedCommand) async -> Bool {
        await change("Couldn't save the command") { [store] in try await store.save(command) }
    }

    func delete(_ command: SavedCommand) async {
        await change("Couldn't delete the command") { [store] in try await store.delete(command.id) }
    }

    @discardableResult
    private func change(_ failure: String, _ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            commands = try await store.commands(for: hostID)
            return true
        } catch {
            notice = Problem(error, on: hostName)
            notice?.title = failure
            return false
        }
    }

    /// Runs the command, or asks first if the owner wants that.
    func tap(_ command: SavedCommand) {
        if command.asksFirst {
            pending = command
        } else {
            start(command)
        }
    }

    func start(_ command: SavedCommand) {
        task?.cancel()
        let run = Run(command: command)
        self.run = run
        task = Task {
            let state = await execute(command)
            if self.run?.id == run.id { self.run?.state = state }
        }
    }

    /// Stops waiting. The computer may still finish the script.
    func stop() {
        task?.cancel()
        if run?.state == .running { run?.state = .stopped }
    }

    func dismissRun() {
        stop()
        run = nil
    }

    /// The script goes through standard input on Mac and Linux, because every account there can see the
    /// arguments of a running program, and the script may hold a password.
    private func remoteCommand(for script: String) -> RemoteCommand {
        var command =
            switch runner.host.platform {
            case .macOS, .linux: RemoteCommand(.script(#"eval "$(cat)""#), standardInput: Secret(script))
            case .windows: RemoteCommand.script(script)
            }
        command.timeout = Self.timeout
        command.maximumOutputBytes = 1024 * 1024
        return command
    }

    private func execute(_ command: SavedCommand) async -> Run.State {
        do {
            let result = try await runner.run(remoteCommand(for: command.script))
            let errors = PowerShellErrors.plainText(result.errorText)
            let parts = [result.outputText, errors].map(DisplayText.block).filter { !$0.isEmpty }
            let output = parts.joined(separator: "\n")
            return .finished(
                output: String(output.suffix(Self.shownCharacters)),
                exitStatus: result.exitStatus,
                isCut: output.count > Self.shownCharacters
            )
        } catch HostConnectionError.timedOut {
            var problem = Problem(HostConnectionError.timedOut, on: hostName)
            problem?.title = "Took too long"
            problem?.message = "No answer after two minutes. The command may still be running on \(hostName)."
            return problem.map { .failed($0) } ?? .stopped
        } catch {
            return Problem(error, on: hostName).map { .failed($0) } ?? .stopped
        }
    }
}
