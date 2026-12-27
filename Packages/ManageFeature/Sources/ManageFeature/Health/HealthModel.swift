import Observation
import PluggedInCore

@MainActor
@Observable
final class HealthModel {
    private(set) var reading: HealthReading?
    private(set) var problem: Problem?
    private let runner: HostRunner

    init(runner: HostRunner) {
        self.runner = runner
    }

    /// Reads the health again and again until the task is cancelled or a problem needs the owner.
    func watch(every interval: Duration = .seconds(5)) async {
        repeat {
            await refresh()
            guard problem == nil else { return }
        } while (try? await Task.sleep(for: interval)) != nil
    }

    func refresh() async {
        do {
            let system = runner.system
            let latest = try await system.health(from: runner.run(system.healthCommand))
            guard !Task.isCancelled else { return }
            reading = latest
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            problem = Problem(error, on: runner.host.name)
        }
    }
}
