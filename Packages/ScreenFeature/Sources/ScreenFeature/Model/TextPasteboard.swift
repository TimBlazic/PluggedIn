import UIKit
import UniformTypeIdentifiers

@MainActor
protocol TextPasteboard {
    /// Changes with every copy, in any app. Asking for it doesn't make iOS ask the owner, unlike reading.
    var changeCount: Int { get }
    var hasText: Bool { get }
    func read() -> String?
    func write(_ text: String)
}

struct SystemPasteboard: TextPasteboard {
    var changeCount: Int { UIPasteboard.general.changeCount }
    var hasText: Bool { UIPasteboard.general.hasStrings }

    func read() -> String? { UIPasteboard.general.string }

    func write(_ text: String) {
        // Universal Clipboard would pass the text on to the owner's other devices.
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true]
        )
    }
}
