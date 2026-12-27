import PluggedInCore

/// Sends input in order, one message at a time.
@MainActor
final class InputQueue {
    private let engine: any ScreenEngine
    private var waiting: [ScreenInput] = []
    private var isSending = false
    private var buttons: PointerButtons = []
    /// The newest input only moved the pointer, without pressing or releasing a button.
    private var endsWithMove = false

    init(engine: any ScreenEngine) {
        self.engine = engine
    }

    func add(_ input: ScreenInput) {
        if joinedLastScroll(input) { return }
        var isMove = false
        if case .pointer(_, let pressed) = input {
            isMove = pressed == buttons
            buttons = pressed
        }
        // On a slow connection only the latest position matters. A press or release has to keep its own.
        if isMove, endsWithMove, !waiting.isEmpty { waiting.removeLast() }
        endsWithMove = isMove
        waiting.append(input)
        guard !isSending else { return }
        isSending = true
        Task { await sendAll() }
    }

    /// Steps that wait go out as one. The engines limit how many that can be, so a page doesn't keep
    /// scrolling long after the fingers stopped when the connection is slow.
    private func joinedLastScroll(_ input: ScreenInput) -> Bool {
        guard case .scroll(let point, let horizontal, let vertical) = input,
            case .scroll(point, let waitingHorizontal, let waitingVertical)? = waiting.last
        else { return false }
        waiting[waiting.count - 1] = .scroll(
            at: point,
            horizontal: waitingHorizontal + horizontal,
            vertical: waitingVertical + vertical
        )
        return true
    }

    private func sendAll() async {
        while !waiting.isEmpty {
            await engine.send(waiting.removeFirst())
        }
        isSending = false
    }
}
