import Foundation

/// Lets only the escape sequences through that a shell on a phone needs.
///
/// Output comes from the computer, so a file shown with `cat` or a hostile server can put any bytes in it. The
/// filter drops whole families that reach outside the text or that the terminal emulator parses with more risk
/// than use: images, status strings, window commands, screen read-back, palette changes and column margins.
/// Unknown commands to the system (OSC) are dropped, and sequences are only passed on once they are complete.
struct TerminalOutputFilter {
    private enum State {
        case ground
        case escape
        case escapeIntermediate
        case control
        case systemCommand
        case systemCommandEscape
        /// Inside a string of a kind that is always dropped, until it ends.
        case droppedString
    }

    private static let maximumControlLength = 256
    /// Enough for a ``ClipboardRequest`` of the largest accepted size in Base64.
    private static let maximumSystemCommandLength = ClipboardRequest.maximumBytes / 3 * 4 + 64

    private var state = State.ground
    private var pending: [UInt8] = []

    mutating func filter(_ data: Data) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(data.count)
        for byte in data { process(byte, into: &output) }
        return output
    }

    private mutating func process(_ byte: UInt8, into output: inout [UInt8]) {
        if state == .ground {
            if byte == Self.escape { begin(.escape) } else { output.append(byte) }
            return
        }
        // CAN and SUB cancel a sequence.
        if byte == 0x18 || byte == 0x1a {
            begin(.ground)
            return
        }
        switch state {
        case .ground: break
        case .escape: processEscape(byte, into: &output)
        case .escapeIntermediate: processIntermediate(byte, into: &output)
        case .control: processControl(byte, into: &output)
        case .systemCommand: processSystemCommand(byte, into: &output)
        case .systemCommandEscape:
            if byte == UInt8(ascii: "\\") {
                finishSystemCommand(into: &output)
            } else {
                begin(.escape)
                process(byte, into: &output)
            }
        case .droppedString:
            if byte == Self.escape { begin(.escape) }
        }
    }

    private mutating func begin(_ newState: State) {
        state = newState
        pending.removeAll(keepingCapacity: pending.capacity <= 4096)
    }

    private mutating func processEscape(_ byte: UInt8, into output: inout [UInt8]) {
        switch byte {
        case UInt8(ascii: "["): begin(.control)
        case UInt8(ascii: "]"): begin(.systemCommand)
        case UInt8(ascii: "P"), UInt8(ascii: "X"), UInt8(ascii: "^"), UInt8(ascii: "_"), UInt8(ascii: "k"):
            begin(.droppedString)
        case UInt8(ascii: "\\"): begin(.ground)
        case Self.escape: begin(.escape)
        case 0x20...0x2f:
            begin(.escapeIntermediate)
            pending.append(byte)
        case 0x30...0x7e:
            output += [Self.escape, byte]
            begin(.ground)
        default: begin(.ground)
        }
    }

    private mutating func processIntermediate(_ byte: UInt8, into output: inout [UInt8]) {
        switch byte {
        case Self.escape: begin(.escape)
        case 0x20...0x2f where pending.count < 4: pending.append(byte)
        case 0x30...0x7e:
            output.append(Self.escape)
            output += pending
            output.append(byte)
            begin(.ground)
        default: begin(.ground)
        }
    }

    private mutating func processControl(_ byte: UInt8, into output: inout [UInt8]) {
        switch byte {
        case Self.escape: begin(.escape)
        // Terminals act on control characters even in the middle of a sequence.
        case 0x00..<0x20: output.append(byte)
        case 0x20...0x3f:
            if pending.count <= Self.maximumControlLength { pending.append(byte) }
        case 0x40...0x7e:
            if pending.count <= Self.maximumControlLength, Self.allowsControl(pending, final: byte) {
                output += [Self.escape, UInt8(ascii: "[")]
                output += pending
                output.append(byte)
            }
            begin(.ground)
        default: begin(.ground)
        }
    }

    private mutating func processSystemCommand(_ byte: UInt8, into output: inout [UInt8]) {
        switch byte {
        case 0x07: finishSystemCommand(into: &output)
        case Self.escape: state = .systemCommandEscape
        default:
            if pending.count <= Self.maximumSystemCommandLength { pending.append(byte) }
        }
    }

    private mutating func finishSystemCommand(into output: inout [UInt8]) {
        if pending.count <= Self.maximumSystemCommandLength, Self.allowsSystemCommand(pending) {
            output += [Self.escape, UInt8(ascii: "]")]
            output += pending
            output += [Self.escape, UInt8(ascii: "\\")]
        }
        begin(.ground)
    }

    private static func allowsControl(_ parameters: [UInt8], final: UInt8) -> Bool {
        let numbers = parameters.split { !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        guard numbers.allSatisfy({ $0.count <= 5 }) else { return false }
        switch final {
        // Window commands and reports.
        case UInt8(ascii: "t"): return false
        // With parameters this sets column margins. Without, it saves the cursor.
        case UInt8(ascii: "s"): return parameters.isEmpty
        // Without parameters this restores the cursor. SwiftTerm mistakes the Kitty keyboard protocol for it.
        case UInt8(ascii: "u"): return parameters.isEmpty
        // A checksum of an area would tell the computer what is on screen.
        case UInt8(ascii: "y"): return !parameters.contains(UInt8(ascii: "*"))
        case UInt8(ascii: "h"), UInt8(ascii: "l"):
            guard parameters.first == UInt8(ascii: "?") else { return true }
            // Switching to 132 columns, allowing that switch, and column margins.
            return numbers.allSatisfy { !["3", "40", "69"].contains(String(decoding: $0, as: UTF8.self)) }
        default: return true
        }
    }

    private static func allowsSystemCommand(_ command: [UInt8]) -> Bool {
        guard command.allSatisfy({ (0x20...0x7e).contains($0) }) else { return false }
        let parts = command.split(
            separator: UInt8(ascii: ";"),
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        guard parts.count == 2 else { return false }
        switch String(decoding: parts[0], as: UTF8.self) {
        // Links.
        case "8": return parts[1].count <= 4096
        // Asking for the text, background and cursor color, which programs do to pick a readable theme.
        case "10", "11", "12": return parts[1].elementsEqual("?".utf8)
        // Setting the clipboard, which the owner has to allow. Reading it is never passed on.
        case "52": return parts[1].last != UInt8(ascii: "?")
        default: return false
        }
    }

    private static let escape: UInt8 = 0x1b
}
