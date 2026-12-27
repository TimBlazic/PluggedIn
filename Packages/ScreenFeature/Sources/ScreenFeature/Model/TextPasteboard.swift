import UIKit
import UniformTypeIdentifiers

@MainActor
protocol TextPasteboard {
    func read() -> String?
    func write(_ text: String)
}

struct SystemPasteboard: TextPasteboard {
    nonisolated init() {}

    func read() -> String? { UIPasteboard.general.string }

    func write(_ text: String) {
        // Universal Clipboard would pass the text on to the owner's other devices.
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true]
        )
    }
}
