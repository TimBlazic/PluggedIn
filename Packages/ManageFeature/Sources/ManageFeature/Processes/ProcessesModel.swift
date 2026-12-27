import Foundation
import Observation
import PluggedInCore

@MainActor
@Observable
final class ProcessesModel {
    struct EndRequest: Identifiable, Equatable {
        let process: RemoteProcess
        let force: Bool
        var id: String { "\(process.id) \(process.startMark) \(force)" }
    }

    var search = ""
    var order = ProcessOrder.processor
    /// Waiting for the owner to confirm.
    var pending: EndRequest?
    /// Waiting for the administrator's password.
    var needsPassword: EndRequest?
    var notice: Problem?
    private(set) var all: [RemoteProcess]?
    private(set) var problem: Problem?
    private let runner: HostRunner

    init(runner: HostRunner) {
        self.runner = runner
    }

    var hostName: String { runner.host.name }
    var canAskToQuit: Bool { runner.system.canAskToQuit }

    var visible: [RemoteProcess] {
        let text = search.trimmingCharacters(in: .whitespaces)
        let matching = (all ?? []).filter {
            text.isEmpty || $0.name.localizedStandardContains(text) || String($0.id) == text
        }
        return order.sort(matching)
    }

    func refresh() async {
        do {
            let system = runner.system
            all = try await system.processes(from: runner.run(system.processListCommand))
            problem = nil
        } catch {
            problem = Problem(error, on: hostName)
        }
    }

    /// Ends the process. When the account isn't allowed to, tries as administrator, first without and then
    /// with a password.
    func end(_ request: EndRequest) async {
        guard let result = await attempt(request, as: .account) else { return }
        guard result.has(.denied), runner.host.platform != .windows else { return await finish(result) }

        guard let result = await attempt(request, as: .administratorWithoutPassword) else { return }
        if result.has(.started) || result.has(.noAdministratorTool) {
            await finish(result)
        } else {
            needsPassword = request
        }
    }

    func end(_ request: EndRequest, password: Secret) async {
        guard let result = await attempt(request, as: .administrator(password: password)) else { return }
        await finish(result)
    }

    private func attempt(_ request: EndRequest, as privilege: Privilege) async -> CommandResult? {
        do {
            return try await runner.run(
                runner.system.endCommand(for: request.process, force: request.force, as: privilege)
            )
        } catch {
            notice = Problem(error, on: hostName)
            return nil
        }
    }

    private func finish(_ result: CommandResult) async {
        do throws(ManageError) {
            if result.has(.changed) {
                throw .failed(
                    "That process already ended and another one took its number. Nothing was closed."
                )
            } else if result.has(.denied) {
                throw .failed("Your account on \(hostName) isn't allowed to end this process.")
            } else if !result.has(.done), !result.has(.gone) {
                throw AdministratorFailure.error(for: result)
            }
        } catch {
            notice = Problem(error, on: hostName)
        }
        // Give the process a moment to close, so the list doesn't still show it.
        try? await Task.sleep(for: .seconds(1))
        await refresh()
    }
}
