/// What the owner does to the computer's screen. Each engine translates this to its own protocol.
public enum ScreenInput: Hashable, Sendable {
    /// The pointer's position and every button held down at that moment.
    case pointer(ScreenPoint, buttons: PointerButtons)
    /// Wheel steps. Positive values scroll right and down.
    case scroll(at: ScreenPoint, horizontal: Int, vertical: Int)
    case key(ScreenKey, isDown: Bool)
    /// Finished text from the phone's keyboard, including characters no single key produces.
    case text(String)
    /// Replaces the computer's clipboard.
    case clipboard(String)
}

public struct PointerButtons: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let primary = PointerButtons(rawValue: 1 << 0)
    public static let secondary = PointerButtons(rawValue: 1 << 1)
    public static let middle = PointerButtons(rawValue: 1 << 2)
}

public enum ScreenKey: Hashable, Sendable {
    /// A key that produces a character, for shortcuts such as Command-C.
    case character(Character)
    case function(Int)
    case shift
    case control
    /// Alt on Windows and Linux, Option on a Mac.
    case option
    /// The Windows key, Super on Linux, or Command on a Mac.
    case command
    case capsLock
    case escape
    case tab
    case returnKey
    case backspace
    case forwardDelete
    case insert
    case up
    case down
    case left
    case right
    case home
    case end
    case pageUp
    case pageDown
}
