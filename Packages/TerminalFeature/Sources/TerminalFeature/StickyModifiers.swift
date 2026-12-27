struct KeyModifiers: OptionSet, Hashable {
    let rawValue: Int

    static let alt = KeyModifiers(rawValue: 1 << 1)
    static let control = KeyModifiers(rawValue: 1 << 2)

    /// The number terminals use for held modifiers in an escape sequence.
    var parameter: Int { rawValue + 1 }
}

/// Ctrl and Alt on the key row. One tap holds a modifier for the next key, a double tap holds it until it is
/// tapped again.
struct StickyModifiers {
    enum State {
        case off
        case once
        case locked
    }

    static let doubleTapInterval = Duration.milliseconds(400)

    private var states: [KeyModifiers: State] = [:]
    private var lastTap: (modifier: KeyModifiers, instant: ContinuousClock.Instant)?

    var isHolding: Bool { states.values.contains { $0 != .off } }

    func state(of modifier: KeyModifiers) -> State {
        states[modifier] ?? .off
    }

    mutating func tap(_ modifier: KeyModifiers, at instant: ContinuousClock.Instant) {
        switch state(of: modifier) {
        case .off:
            states[modifier] = .once
        case .once:
            let isDoubleTap =
                lastTap.map { $0.modifier == modifier && instant - $0.instant <= Self.doubleTapInterval }
                ?? false
            states[modifier] = isDoubleTap ? .locked : .off
        case .locked:
            states[modifier] = .off
        }
        lastTap = (modifier, instant)
    }

    mutating func take() -> KeyModifiers {
        let held = states.filter { $0.value != .off }
        states = held.filter { $0.value == .locked }
        return KeyModifiers(held.keys)
    }
}
