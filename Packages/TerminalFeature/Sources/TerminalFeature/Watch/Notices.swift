import PluggedInCore
import UserNotifications

/// What the owner is told when work they left alone comes to an end.
struct Notice: Equatable, Sendable {
    let title: String
    let text: String
    let host: Host.ID
}

@MainActor
protocol NoticePosting {
    /// Asks the owner the first time.
    func isAllowed() async -> Bool
    func post(_ notice: Notice) async
}

struct SystemNotices: NoticePosting {
    func isAllowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
            ?? false
    }

    func post(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.text
        content.sound = .default
        content.userInfo = [WorkWatcher.hostKey: notice.host.uuidString]
        let request = UNNotificationRequest(
            identifier: notice.host.uuidString,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
