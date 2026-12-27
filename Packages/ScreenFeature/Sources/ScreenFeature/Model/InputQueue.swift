import PluggedInCore

/// Sends input in order, one message at a time.
@MainActor
final class InputQueue {
    private let engine: any ScreenEngine
    private var waiting: [ScreenInput] = []
    private var isSending = false

    init(engine: any ScreenEngine) {
        self.engine = engine
    }

    func add(_ input: ScreenInput) {
        // On a slow connection only the latest position matters.
        if case .pointer(_, let buttons) = input, case .pointer(_, buttons) = waiting.last {
            waiting.removeLast()
        }
        waiting.append(input)
        guard !isSending else { return }
        isSending = true
        Task { await sendAll() }
    }

    private func sendAll() async {
        while !waiting.isEmpty {
            await engine.send(waiting.removeFirst())
        }
        isSending = false
    }
}
