import Foundation
import ManageFeature
import Observation
import PluggedInCore

/// How a computer is doing, as far as the app can tell from outside.
enum HostStatus: Equatable {
    case checking
    case on(HostVitals)
    /// It answers, but this iPhone isn't paired with it.
    case unpaired
    /// It doesn't answer, but it can be woken.
    case asleep
    case waking
    case unreachable

    var isOn: Bool {
        switch self {
        case .on, .unpaired: true
        case .checking, .asleep, .waking, .unreachable: false
        }
    }

    var isBusy: Bool {
        if case .on(let vitals) = self { (vitals.processor ?? 0) >= 0.85 } else { false }
    }

    /// Computers that need waking or can't be reached come last.
    var isLast: Bool { !isOn && self != .checking }
}

@Observable
final class HomeModel {
    var notice: Problem?
    private(set) var statuses: [Host.ID: HostStatus] = [:]
    private let app: AppModel
    /// Until when a computer that was sent a signal counts as waking up.
    @ObservationIgnored private var wakingUntil: [Host.ID: ContinuousClock.Instant] = [:]

    init(app: AppModel) {
        self.app = app
    }

    func status(of host: Host) -> HostStatus { statuses[host.id] ?? .checking }

    /// The owner's order, with the ones that are off at the end.
    var hosts: [Host] {
        app.hosts.filter { !status(of: $0).isLast } + app.hosts.filter { status(of: $0).isLast }
    }

    /// Checks every computer again and again until the task is cancelled.
    func watch(every interval: Duration = .seconds(15)) async {
        repeat { await refresh() } while (try? await Task.sleep(for: interval)) != nil
    }

    func refresh() async {
        await withTaskGroup { group in
            for host in app.hosts {
                group.addTask { await self.refresh(host) }
            }
        }
    }

    func wake(_ host: Host) async {
        guard let helper = app.wakeHelper(for: host), statuses[host.id] != .waking else { return }
        statuses[host.id] = .waking
        wakingUntil[host.id] = .now + .seconds(90)
        do {
            try await app.dependencies.status.sendWakeSignal(to: host, from: helper)
        } catch {
            wakingUntil[host.id] = nil
            statuses[host.id] = .asleep
            notice = Problem(error, on: helper.name)
        }
    }

    private func refresh(_ host: Host) async {
        let status = await currentStatus(of: host)
        if !Task.isCancelled { statuses[host.id] = status }
    }

    private func currentStatus(of host: Host) async -> HostStatus {
        guard await app.dependencies.reachability.reachability(of: host) == .online else {
            if let deadline = wakingUntil[host.id], deadline > .now { return .waking }
            return host.wake == nil ? .unreachable : .asleep
        }
        wakingUntil[host.id] = nil
        guard await app.isPaired(host) else { return .unpaired }
        return .on((try? await app.dependencies.status.vitals(of: host)) ?? HostVitals())
    }
}
