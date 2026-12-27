import Observation
import PluggedInCore

@MainActor
@Observable
final class WakeModel {
    enum State: Equatable {
        case idle
        case sending
        /// The signal is out, and the app is checking whether the computer answers.
        case waiting
        case awake
        case noAnswer
    }

    var notice: Problem?
    private(set) var state = State.idle
    let host: Host
    /// The computer that sends the signal, if the owner chose one and it's still in the app.
    let helper: Host?
    private let connector: any HostConnecting
    private let reachability: any HostReachabilityChecking
    private let checkInterval: Duration
    private let checks: Int

    init(
        host: Host,
        helper: Host?,
        connector: any HostConnecting,
        reachability: any HostReachabilityChecking,
        checkInterval: Duration = .seconds(5),
        checks: Int = 12
    ) {
        self.host = host
        self.helper = helper.flatMap { $0.id == host.wake?.helper && $0.id != host.id ? $0 : nil }
        self.connector = connector
        self.reachability = reachability
        self.checkInterval = checkInterval
        self.checks = checks
    }

    var isBusy: Bool { state == .sending || state == .waiting }

    func wake() async {
        guard !isBusy, let address = host.wake?.macAddress, let helper else { return }
        state = .sending
        do {
            let runner = HostRunner(host: helper, connector: connector)
            let result = try await runner.run(runner.system.wakeCommand(for: address))
            if result.has(.unsupported) {
                throw ManageError.failed("\(helper.name) needs Perl or Python to send the wake signal.")
            }
            guard result.has(.done) else {
                throw result.shortError.map(ManageError.failed) ?? ManageError.unexpectedOutput
            }
        } catch {
            state = .idle
            notice = Problem(error, on: helper.name)
            return
        }
        state = .waiting
        for _ in 0..<checks {
            if await reachability.reachability(of: host) == .online {
                state = .awake
                return
            }
            guard (try? await Task.sleep(for: checkInterval)) != nil else {
                state = .idle
                return
            }
        }
        state = .noAnswer
    }
}
