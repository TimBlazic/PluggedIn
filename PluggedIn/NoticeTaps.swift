import PluggedInCore
import TerminalFeature
import UserNotifications

/// Shows notifications while the app is open too, and leads from a tapped one to its computer.
final class NoticeTaps: NSObject, UNUserNotificationCenterDelegate {
    private let open: (Host.ID) -> Void

    init(open: @escaping (Host.ID) -> Void) {
        self.open = open
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let text = response.notification.request.content.userInfo[WorkWatcher.hostKey] as? String
        guard let id = text.flatMap(UUID.init) else { return }
        await openComputer(id)
    }

    private func openComputer(_ id: Host.ID) { open(id) }
}
