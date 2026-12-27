/// Keys an iPhone keyboard doesn't have.
enum TerminalKey {
    case escape
    case tab
    case up
    case down
    case right
    case left

    /// The bytes xterm sends for this key.
    func bytes(with modifiers: KeyModifiers, in state: TerminalInputState) -> [UInt8] {
        switch self {
        case .escape: return modifiers.contains(.alt) ? [0x1b, 0x1b] : [0x1b]
        case .tab: return modifiers.contains(.alt) ? [0x1b, 0x09] : [0x09]
        case .up: return Self.arrow("A", modifiers, state)
        case .down: return Self.arrow("B", modifiers, state)
        case .right: return Self.arrow("C", modifiers, state)
        case .left: return Self.arrow("D", modifiers, state)
        }
    }

    private static func arrow(
        _ letter: String,
        _ modifiers: KeyModifiers,
        _ state: TerminalInputState
    ) -> [UInt8] {
        if !modifiers.isEmpty { return Array("\u{1b}[1;\(modifiers.parameter)\(letter)".utf8) }
        return Array("\u{1b}\(state.isApplicationCursor ? "O" : "[")\(letter)".utf8)
    }
}
