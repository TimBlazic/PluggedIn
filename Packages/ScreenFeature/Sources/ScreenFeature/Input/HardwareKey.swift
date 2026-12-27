import PluggedInCore
import UIKit

/// One key of a keyboard connected to the phone.
struct HardwareKey {
    typealias Code = UIKeyboardHIDUsage

    var code: Code
    /// What the key writes with the modifiers that are held.
    var characters = ""
    /// What the key writes without them.
    var plainCharacters = ""
    var isControlDown = false
    var isOptionDown = false
    var isCommandDown = false

    /// The computer's key, for keys that don't write anything.
    var screenKey: ScreenKey? {
        switch code {
        case .keyboardLeftShift, .keyboardRightShift: .shift
        case .keyboardLeftControl, .keyboardRightControl: .control
        case .keyboardLeftAlt, .keyboardRightAlt: .option
        case .keyboardLeftGUI, .keyboardRightGUI: .command
        case .keyboardEscape: .escape
        case .keyboardTab: .tab
        case .keyboardReturnOrEnter, .keypadEnter: .returnKey
        case .keyboardDeleteOrBackspace: .backspace
        case .keyboardDeleteForward: .forwardDelete
        case .keyboardInsert: .insert
        case .keyboardUpArrow: .up
        case .keyboardDownArrow: .down
        case .keyboardLeftArrow: .left
        case .keyboardRightArrow: .right
        case .keyboardHome: .home
        case .keyboardEnd: .end
        case .keyboardPageUp: .pageUp
        case .keyboardPageDown: .pageDown
        default: functionKey
        }
    }

    private var functionKey: ScreenKey? {
        let first = Code.keyboardF1.rawValue
        let last = Code.keyboardF12.rawValue
        return (first...last).contains(code.rawValue) ? .function(code.rawValue - first + 1) : nil
    }
}

extension HardwareKey {
    @MainActor
    init(_ key: UIKey) {
        self.init(
            code: key.keyCode,
            characters: key.characters,
            plainCharacters: key.charactersIgnoringModifiers,
            isControlDown: key.modifierFlags.contains(.control),
            isOptionDown: key.modifierFlags.contains(.alternate),
            isCommandDown: key.modifierFlags.contains(.command)
        )
    }
}

extension UIKeyboardHIDUsage {
    static let leftOption = UIKeyboardHIDUsage.keyboardLeftAlt
}
