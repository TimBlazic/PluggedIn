import Foundation
import PluggedInCore

/// Who is using a Mac's desktop, and whether it's locked.
struct MacDesktop: Equatable {
    /// The short and the full name of the account on the display.
    var names: [String]
    var isLocked: Bool

    /// macOS has no command for this, but the system's registry lists the sessions with their lock.
    static let command = RemoteCommand(
        .script(
            """
            /usr/sbin/ioreg -n Root -d1 -a | /usr/bin/plutil -extract IOConsoleUsers xml1 -o - -
            """
        ),
        timeout: .seconds(5)
    )

    /// - Returns: `nil` when nobody is logged in at the display, or the answer isn't what macOS normally gives.
    init?(_ result: CommandResult) {
        guard result.isSuccess,
            let list = try? PropertyListSerialization.propertyList(from: result.standardOutput, format: nil),
            let sessions = list as? [[String: Any]],
            let shown = sessions.first(where: { $0["kCGSSessionOnConsoleKey"] as? Bool == true }),
            shown["kCGSessionLoginDoneKey"] as? Bool == true
        else { return nil }
        names = ["kCGSSessionUserNameKey", "kCGSessionLongUserNameKey"].compactMap { shown[$0] as? String }
        // The key is there only while the screen is locked.
        isLocked = shown["CGSSessionScreenIsLocked"] as? Bool == true
    }

    func belongs(to username: String) -> Bool {
        names.contains { $0.compare(username, options: .caseInsensitive) == .orderedSame }
    }
}
