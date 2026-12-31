import Foundation
import Observation
import PluggedInCore

/// The commands the owner ran on one computer and what they printed. Kept only while the screen is open.
@MainActor
@Observable
final class CommandTranscript {
    struct Entry: Identifiable, Equatable {
        enum State: Equatable {
            case running
            case finished(output: String, exitStatus: Int?, isCut: Bool)
            case failed(String)
            case stopped
        }

        let id = UUID()
        let command: String
        var state = State.running
    }

    static let shownCharacters = 20_000

    let host: Host
    private(set) var entries: [Entry] = []
    /// Where the next command runs. `nil` is the home folder.
    private(set) var folder: String?
    private let connector: any HostConnecting
    @ObservationIgnored private var task: Task<Void, Never>?

    init(host: Host, connector: any HostConnecting) {
        self.host = host
        self.connector = connector
    }

    var isRunning: Bool { entries.last?.state == .running }

    /// One at a time, because the next command may depend on the folder this one ends in.
    func run(_ text: String) {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isRunning else { return }
        let entry = Entry(command: command)
        entries.append(entry)
        task = Task {
            let state = await execute(
                CommandScript(command: command, folder: folder, platform: host.platform)
            )
            guard let index = entries.firstIndex(where: { $0.id == entry.id }),
                entries[index].state == .running
            else { return }
            entries[index].state = state
        }
    }

    /// Returns when the running command has ended, and throws if it isn't known how.
    func waitForEnd() async throws -> TerminalJob.Ending {
        await task?.value
        guard case .finished = entries.last?.state else { throw HostConnectionError.channelRefused }
        return .finished
    }

    func stop() {
        guard isRunning else { return }
        task?.cancel()
        entries[entries.count - 1].state = .stopped
    }

    private func execute(_ script: CommandScript) async -> Entry.State {
        let session: any HostSession
        do {
            session = try await connector.connect(to: host)
        } catch {
            return .failed(Self.explanation(of: TerminalProblem(error), on: host.name))
        }
        do {
            let result = try await session.run(script.remoteCommand)
            try Task.checkCancellation()
            let (printed, endedIn) = script.read(result.outputText + result.errorText)
            if let endedIn { folder = endedIn }
            let output = PlainOutput.text(printed)
            return .finished(
                output: String(output.suffix(Self.shownCharacters)),
                exitStatus: result.exitStatus,
                isCut: output.count > Self.shownCharacters
            )
        } catch HostConnectionError.timedOut {
            return .failed(
                "Not finished after an hour. It may still be running on \(host.name). Use the full terminal for long commands."
            )
        } catch HostConnectionError.outputTooLarge {
            return .failed("It printed too much to show here. Use the full terminal.")
        } catch CommandEncodingError.tooLong {
            return .failed("This command is too long for Windows.")
        } catch {
            return .failed(Self.explanation(of: TerminalProblem(error), on: host.name))
        }
    }

    private static func explanation(of problem: TerminalProblem, on name: String) -> String {
        "\(problem.title(for: name)). \(problem.message)"
    }
}
