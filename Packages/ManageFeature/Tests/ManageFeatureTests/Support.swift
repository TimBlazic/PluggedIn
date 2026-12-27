import Foundation
import PluggedInCore
import Synchronization

@testable import ManageFeature

extension Host {
    static let mac = Host.samples[0]
    static let windows = Host.samples[1]
    static let linux = Host.samples[2]
}

func output(_ text: String, error: String = "", exitStatus: Int? = 0) -> CommandResult {
    CommandResult(exitStatus: exitStatus, standardOutput: Data(text.utf8), standardError: Data(error.utf8))
}

/// Answers commands in order and remembers them.
final class ScriptedConnector: HostConnecting {
    typealias Answer = Result<CommandResult, any Error>

    private let state: Mutex<(answers: [Answer], commands: [RemoteCommand], hosts: [Host])>
    private let connectError: (any Error)?

    init(_ answers: [Answer] = [], connectError: (any Error)? = nil) {
        state = Mutex((answers, [], []))
        self.connectError = connectError
    }

    var commands: [RemoteCommand] { state.withLock { $0.commands } }
    var hosts: [Host] { state.withLock { $0.hosts } }

    func connect(to host: Host) async throws -> any HostSession {
        state.withLock { $0.hosts.append(host) }
        if let connectError { throw connectError }
        return FakeHostSession { [self] command in
            try state.withLock { state in
                state.commands.append(command)
                return state.answers.isEmpty ? .success(output("")) : state.answers.removeFirst()
            }.get()
        }
    }
}

extension RemoteCommand {
    var text: String {
        switch body {
        case .program(let name, let arguments): ([name] + arguments).joined(separator: " ")
        case .script(let text): text
        }
    }
}

let aProcess = RemoteProcess(
    id: 512,
    startMark: "Fri Dec 11 22:13:59 2026",
    name: "Editor",
    cpuPercent: 1,
    memory: 1
)
