/// The part of the terminal view that the model reads and writes.
@MainActor
protocol TerminalSurface: AnyObject {
    var inputState: TerminalInputState { get }
    /// Shows output that went through ``TerminalOutputFilter``.
    func show(_ output: ArraySlice<UInt8>)
    /// Sends bytes to the shell as they are.
    func send(_ bytes: [UInt8])
    /// Types text as the keyboard does.
    func insertText(_ text: String)
    func hideKeyboard()
}

/// What the program in the terminal asked for that changes how input is sent.
struct TerminalInputState: Equatable {
    var isApplicationCursor = false
    var isBracketedPaste = false
}

enum TerminalReset {
    /// Undoes what a program from the previous shell left switched on, and keeps the text on screen.
    static let sequence = [
        "\u{1b}[?47l",
        "\u{1b}[?9;1000;1002;1003;1004;1005;1006;1015;1016;2004;2026l",
        "\u{1b}[!p",
        "\r\n",
    ].joined()
}
