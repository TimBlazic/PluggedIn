import Foundation
import Observation
import PluggedInCore
import UIKit
import UniformTypeIdentifiers

/// Moves text between the clipboards when the owner asks, without keeping it.
@MainActor
@Observable
final class ClipboardModel {
    enum Outcome: String {
        case copied = "Copied"
        case sent = "Sent"
    }

    var notice: Problem?
    private(set) var outcome: Outcome?
    private(set) var isWorking = false
    private let runner: HostRunner
    private let commands: ClipboardCommands?
    private let copy: @MainActor (String) -> Void

    init(runner: HostRunner, copy: @escaping @MainActor (String) -> Void = ClipboardModel.copyToPhone) {
        self.runner = runner
        self.copy = copy
        commands = runner.system.clipboard
    }

    var isAvailable: Bool { commands != nil }

    func copyFromComputer() async {
        await exchange { commands in
            let text = try await self.output(of: commands.read)
            guard !text.isEmpty else {
                throw ManageError.failed("There's no text on the clipboard of \(self.runner.host.name).")
            }
            self.copy(text)
            return .copied
        }
    }

    func send(_ text: String?) async {
        await exchange { commands in
            guard let text, !text.isEmpty else {
                throw ManageError.failed("There's no text on this phone's clipboard.")
            }
            guard text.utf8.count <= ClipboardCommands.maximumLength else {
                throw ManageError.failed("The text on the clipboard is too long to send.")
            }
            _ = try await self.output(of: commands.write(text))
            return .sent
        }
    }

    private func exchange(_ work: (ClipboardCommands) async throws -> Outcome) async {
        guard let commands, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        outcome = nil
        do {
            outcome = try await work(commands)
        } catch {
            notice = Problem(error, on: runner.host.name)
        }
    }

    private func output(of command: RemoteCommand) async throws -> String {
        let result = try await runner.run(command)
        if result.exitStatus == ClipboardCommands.missingToolStatus {
            throw ManageError.failed(
                """
                Plugged In can't reach the clipboard of \(runner.host.name). Someone has to be logged in to its \
                desktop, and it needs wl-clipboard or xclip.
                """
            )
        }
        guard result.isSuccess else {
            throw ManageError.failed(result.shortError ?? "\(runner.host.name) couldn't use its clipboard.")
        }
        return result.outputText
    }

    private static func copyToPhone(_ text: String) {
        // Universal Clipboard would pass the text on to the owner's other devices.
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true]
        )
    }
}
