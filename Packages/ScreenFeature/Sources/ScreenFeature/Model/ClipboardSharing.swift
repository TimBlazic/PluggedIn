import Foundation
import Observation

/// Decides when the clipboard moves by itself between the phone and one computer. It's off until the owner
/// turns it on for that computer, and it keeps no copied text on disk.
@MainActor
@Observable
final class ClipboardSharing {
    /// How long a computer may take to report the clipboard it had before the phone's replaced it.
    private static let settlingTime: Duration = .seconds(2)

    var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: switchKey)
            // Only what is copied from now on is shared.
            if isOn { seenCount = pasteboard.changeCount }
        }
    }

    private let pasteboard: any TextPasteboard
    private let defaults: UserDefaults
    private let switchKey: String
    private let countKey: String
    @ObservationIgnored private var lastText: String?
    @ObservationIgnored private var settled: ContinuousClock.Instant?

    init(hostID: UUID, pasteboard: any TextPasteboard, defaults: UserDefaults) {
        self.pasteboard = pasteboard
        self.defaults = defaults
        switchKey = "sharesClipboard.\(hostID)"
        countKey = "sharedClipboardCount.\(hostID)"
        isOn = defaults.bool(forKey: switchKey)
    }

    /// The phone's clipboard as it was last exchanged with this computer.
    private var seenCount: Int {
        get { defaults.integer(forKey: countKey) }
        set { defaults.set(newValue, forKey: countKey) }
    }

    var hasNewPhoneText: Bool {
        isOn && pasteboard.changeCount != seenCount && pasteboard.hasText
    }

    /// Text just sent to the computer wins over what the computer had.
    func connected(sentToComputer: Bool) {
        settled = sentToComputer ? .now + Self.settlingTime : nil
    }

    /// Whether text from the computer goes to the phone's clipboard. A computer also reports what it was sent.
    func accepts(_ text: String, isPrivate: Bool) -> Bool {
        guard isOn, !isPrivate, !text.isEmpty, text != lastText else { return false }
        return settled.map { .now >= $0 } ?? true
    }

    func noteExchange(of text: String) {
        lastText = text
        seenCount = pasteboard.changeCount
    }
}
