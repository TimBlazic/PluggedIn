import PluggedInCore

/// One input message of the RDP protocol.
enum RDPInput: Hashable {
    case pointer(flags: UInt16, x: UInt16, y: UInt16)
    case scancode(UInt32, isDown: Bool)
    case unicode(UInt16, isDown: Bool)
    case clipboard(String)
}

/// Turns the owner's input into RDP messages and remembers what is held down.
struct InputTranslator {
    /// Where the owner last put the pointer.
    private(set) var position: ScreenPoint?
    private var buttons: PointerButtons = []
    private var heldKeys: [ScreenKey] = []

    private static let maximumWheelSteps = 50

    mutating func messages(for input: ScreenInput) -> [RDPInput] {
        switch input {
        case .pointer(let point, let buttons):
            return move(to: point) + press(buttons)
        case .scroll(let point, let horizontal, let vertical):
            // RDP counts up as positive, the opposite of `ScreenInput`.
            return move(to: point)
                + wheel(PointerFlags.horizontalWheel, steps: horizontal, isPositive: horizontal > 0)
                + wheel(PointerFlags.wheel, steps: vertical, isPositive: vertical < 0)
        case .key(let key, let isDown):
            heldKeys.removeAll { $0 == key }
            if isDown { heldKeys.append(key) }
            return Self.messages(for: key, isDown: isDown)
        case .text(let text):
            return text.flatMap(Self.messages(typing:))
        case .clipboard(let text):
            return [.clipboard(text)]
        }
    }

    /// Lets go of everything, so no key or button stays down on the computer after the session.
    mutating func releaseAll() -> [RDPInput] {
        let keys = heldKeys.reversed().flatMap { Self.messages(for: $0, isDown: false) }
        heldKeys = []
        return keys + press([])
    }

    // MARK: - Pointer

    private enum PointerFlags {
        static let move: UInt16 = 0x0800
        static let down: UInt16 = 0x8000
        static let wheel: UInt16 = 0x0200
        static let horizontalWheel: UInt16 = 0x0400
        static let rotationMask: UInt16 = 0x01FF
        static let buttons: [(PointerButtons, UInt16)] = [
            (.primary, 0x1000), (.secondary, 0x2000), (.middle, 0x4000),
        ]
    }

    private func message(_ flags: UInt16) -> RDPInput {
        .pointer(
            flags: flags,
            x: UInt16(clamping: position?.x ?? 0),
            y: UInt16(clamping: position?.y ?? 0)
        )
    }

    private mutating func move(to point: ScreenPoint) -> [RDPInput] {
        guard point != position else { return [] }
        position = point
        return [message(PointerFlags.move)]
    }

    private mutating func press(_ pressed: PointerButtons) -> [RDPInput] {
        let changed = buttons.symmetricDifference(pressed)
        buttons = pressed
        return PointerFlags.buttons.filter { changed.contains($0.0) }.map { button, flag in
            message(pressed.contains(button) ? flag | PointerFlags.down : flag)
        }
    }

    private func wheel(_ flag: UInt16, steps: Int, isPositive: Bool) -> [RDPInput] {
        let oneStep: Int16 = isPositive ? 120 : -120
        let rotation = UInt16(bitPattern: oneStep) & PointerFlags.rotationMask
        let count = min(steps.magnitude, UInt(Self.maximumWheelSteps))
        return Array(repeating: message(flag | rotation), count: Int(count))
    }

    // MARK: - Keys

    private static func messages(typing character: Character) -> [RDPInput] {
        switch character {
        case "\n", "\r", "\r\n":
            messages(for: .returnKey, isDown: true) + messages(for: .returnKey, isDown: false)
        case "\t":
            messages(for: .tab, isDown: true) + messages(for: .tab, isDown: false)
        default:
            character.utf16.flatMap { unit in
                [RDPInput.unicode(unit, isDown: true), .unicode(unit, isDown: false)]
            }
        }
    }

    private static func messages(for key: ScreenKey, isDown: Bool) -> [RDPInput] {
        if let scancode = scancode(for: key) { return [.scancode(scancode, isDown: isDown)] }
        guard case .character(let character) = key else { return [] }
        return character.utf16.map { .unicode($0, isDown: isDown) }
    }

    private static func scancode(for key: ScreenKey) -> UInt32? {
        let extended: UInt32 = 0x0100
        return switch key {
        case .character(let character):
            character.lowercased().first.flatMap { characterScancodes[$0] }
        case .function(let number):
            switch number {
            case 1...10: 0x3B + UInt32(number - 1)
            case 11...12: 0x57 + UInt32(number - 11)
            case 13...23: 0x64 + UInt32(number - 13)
            case 24: 0x76
            default: nil
            }
        case .shift: 0x2A
        case .control: 0x1D
        case .option: 0x38
        case .command: extended | 0x5B
        case .capsLock: 0x3A
        case .escape: 0x01
        case .tab: 0x0F
        case .returnKey: 0x1C
        case .backspace: 0x0E
        case .forwardDelete: extended | 0x53
        case .insert: extended | 0x52
        case .up: extended | 0x48
        case .down: extended | 0x50
        case .left: extended | 0x4B
        case .right: extended | 0x4D
        case .home: extended | 0x47
        case .end: extended | 0x4F
        case .pageUp: extended | 0x49
        case .pageDown: extended | 0x51
        }
    }

    /// The US layout, which the session asks the computer to use.
    private static let characterScancodes: [Character: UInt32] = {
        let rows: [(first: UInt32, keys: String)] = [
            (0x02, "1234567890-="), (0x10, "qwertyuiop[]"), (0x1E, "asdfghjkl;'`"), (0x2B, "\\zxcvbnm,./"),
            (0x39, " "),
        ]
        var codes: [Character: UInt32] = [:]
        for row in rows {
            for (offset, key) in row.keys.enumerated() { codes[key] = row.first + UInt32(offset) }
        }
        return codes
    }()
}
