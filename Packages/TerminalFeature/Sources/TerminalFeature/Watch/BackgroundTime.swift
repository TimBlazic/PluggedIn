import BackgroundTasks
import UIKit

/// Keeps the app running after the owner leaves it.
@MainActor
protocol BackgroundTime: AnyObject {
    /// - Parameter expired: Called when iOS wants the app to stop, or the owner stopped it there.
    func begin(title: String, subtitle: String, expired: @escaping @MainActor () -> Void) async
    func end()
}

/// iOS shows this work to the owner while the app is in the background, and lets them stop it.
@MainActor
final class ContinuedTime: BackgroundTime {
    /// `Info.plist` allows identifiers that start like this.
    private static let prefix = (Bundle.main.bundleIdentifier ?? "") + ".watch."
    /// How long the bar takes to fill to about two thirds. Nobody knows how long the work really takes, and iOS
    /// first stops work that shows no progress.
    private static let pace: Double = 20 * 60

    private let identifier = prefix + UUID().uuidString
    private let began = Date.now
    private var task: BGContinuedProcessingTask?
    private var progress: Task<Void, Never>?
    private var shortTime = UIBackgroundTaskIdentifier.invalid
    private var expired: (@MainActor () -> Void)?
    private var hasEnded = false

    func begin(title: String, subtitle: String, expired: @escaping @MainActor () -> Void) async {
        self.expired = expired
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) {
            [weak self] task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return }
                guard let self, !self.hasEnded else { return task.setTaskCompleted(success: true) }
                self.run(task)
            }
        }
        let request = BGContinuedProcessingTaskRequest(
            identifier: identifier,
            title: title,
            subtitle: subtitle
        )
        request.strategy = .fail
        do {
            guard isRegistered else { throw CocoaError(.featureUnsupported) }
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Without it, iOS still gives an app about half a minute.
            shortTime = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.expire() }
            }
        }
    }

    func end() {
        guard !hasEnded else { return }
        hasEnded = true
        progress?.cancel()
        task?.progress.completedUnitCount = task?.progress.totalUnitCount ?? 0
        task?.setTaskCompleted(success: true)
        task = nil
        if shortTime != .invalid { UIApplication.shared.endBackgroundTask(shortTime) }
    }

    private func run(_ task: BGContinuedProcessingTask) {
        self.task = task
        task.progress.totalUnitCount = 1000
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.expire() }
        }
        progress = Task { [weak self] in
            while !Task.isCancelled {
                self?.showProgress()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func showProgress() {
        let filled = 1 - exp(began.timeIntervalSinceNow / Self.pace)
        task?.progress.completedUnitCount = Int64(filled * 1000)
    }

    private func expire() {
        guard !hasEnded else { return }
        hasEnded = true
        progress?.cancel()
        expired?()
        task?.setTaskCompleted(success: false)
        task = nil
        if shortTime != .invalid { UIApplication.shared.endBackgroundTask(shortTime) }
    }
}
