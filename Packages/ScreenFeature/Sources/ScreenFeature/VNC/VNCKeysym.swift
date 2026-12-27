import Foundation
import PluggedInCore

/// The X11 key numbers VNC uses.
enum VNCKeysym {
    static func keysym(for key: ScreenKey, onMac isMac: Bool) -> UInt32? {
        switch key {
        case .character(let character): keysyms(for: character).first
        case .function(let number): (1...24).contains(number) ? 0xFFBE + UInt32(number - 1) : nil
        case .shift: 0xFFE1
        case .control: 0xFFE3
        // Screen Sharing takes Meta as Option, and both Alt and Super as Command.
        case .option: isMac ? 0xFFE7 : 0xFFE9
        case .command: 0xFFEB
        case .capsLock: 0xFFE5
        case .escape: 0xFF1B
        case .tab: 0xFF09
        case .returnKey: 0xFF0D
        case .backspace: 0xFF08
        case .forwardDelete: 0xFFFF
        case .insert: 0xFF63
        case .up: 0xFF52
        case .down: 0xFF54
        case .left: 0xFF51
        case .right: 0xFF53
        case .home: 0xFF50
        case .end: 0xFF57
        case .pageUp: 0xFF55
        case .pageDown: 0xFF56
        }
    }

    /// More than one for a character made of several parts, such as many emoji.
    static func keysyms(for character: Character) -> [UInt32] {
        if character.isNewline { return [0xFF0D] }
        return String(character).precomposedStringWithCanonicalMapping.unicodeScalars.compactMap { scalar in
            switch scalar.value {
            case 0x09: 0xFF09
            case 0x20...0x7E, 0xA0...0xFF: scalar.value
            case 0x100...: 0x0100_0000 | scalar.value
            default: nil
            }
        }
    }
}
