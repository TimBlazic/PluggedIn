import SwiftTerm
import UIKit

/// SwiftTerm's view, with input going through the model and everything that reaches outside the terminal
/// switched off or left to the owner.
final class ShellView: TerminalView, TerminalSurface {
    private let model: TerminalModel
    private let events: ShellViewEvents
    var onPinch: (Double) -> Void = { _ in }

    init(model: TerminalModel, fontSize: Double) {
        self.model = model
        events = ShellViewEvents(model: model)
        super.init(frame: .zero, font: Self.font(ofSize: fontSize))

        getTerminal().changeHistorySize(5000)
        getTerminal().setCursorStyle(.steadyBlock)
        terminalDelegate = events
        inputAccessoryView = nil
        nativeBackgroundColor = Self.background
        nativeForegroundColor = UIColor(white: 0.92, alpha: 1)
        backgroundColor = Self.background
        caretColor = .systemGreen
        keyboardAppearance = .dark
        allowMouseReporting = false

        let tap = UITapGestureRecognizer(target: self, action: #selector(followTappedLink))
        tap.cancelsTouchesInView = false
        tap.delegate = events
        addGestureRecognizer(tap)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    static let background = UIColor(white: 0.07, alpha: 1)

    static func font(ofSize size: Double) -> UIFont {
        .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    // MARK: - Size

    override func layoutSubviews() {
        super.layoutSubviews()
        reportSize()
    }

    func reportSize() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let terminal = getTerminal()
        model.resize(to: .init(columns: terminal.cols, rows: terminal.rows))
    }

    // MARK: - Input

    var inputState: TerminalInputState {
        let terminal = getTerminal()
        return TerminalInputState(
            isApplicationCursor: terminal.applicationCursor,
            isBracketedPaste: terminal.bracketedPasteMode
        )
    }

    override func insertText(_ text: String) {
        let held = model.takeModifiers()
        // Alt sends Esc first. SwiftTerm's own Alt modifier doesn't work together with Control.
        if held.contains(.alt) { send([0x1b]) }
        controlModifier = held.contains(.control)
        super.insertText(text)
        controlModifier = false
    }

    func hideKeyboard() {
        _ = resignFirstResponder()
    }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        model.paste(text)
    }

    // MARK: - Output

    func show(_ output: ArraySlice<UInt8>) {
        feed(byteArray: output)
    }

    /// While a program listens to the mouse, touches go to it. Otherwise new output would clear the selection.
    override func mouseModeChanged(source: Terminal) {
        super.mouseModeChanged(source: source)
        allowMouseReporting = source.mouseMode != .off
    }

    // MARK: - Gestures

    @objc private func followTappedLink(_ tap: UITapGestureRecognizer) {
        guard let link = link(at: tap.location(in: self)) else { return }
        model.followLink(link)
    }

    /// The address behind a marked link (OSC 8), or one written out in the text.
    func link(at point: CGPoint) -> String? {
        guard let cellHeight = cellSizeInPixels(source: getTerminal())?.height, cellHeight > 0 else {
            return nil
        }
        let cellWidth = "W".size(withAttributes: [.font: font]).width
        let lineHeight = CGFloat(cellHeight) / (window?.contentScaleFactor ?? 1)
        let column = Int(point.x / cellWidth)
        let row = Int(point.y / lineHeight)
        let lineCount = Int((contentSize.height / lineHeight).rounded())
        guard point.x >= 0, point.y >= 0, column < getTerminal().cols, row < lineCount else { return nil }

        // The payload has the form "parameters;address".
        if let payload = line(at: row)?[column].getPayload() as? String,
            let separator = payload.firstIndex(of: ";")
        {
            return String(payload[payload.index(after: separator)...])
        }
        return WrittenLink.find(atColumn: column, row: row, columns: getTerminal().cols, rows: 0..<lineCount)
        {
            line(at: $0)
        }
    }

    /// Any line, scrolled away or not. SwiftTerm only gives out lines counted from the top of its display.
    private func line(at row: Int) -> BufferLine? {
        let terminal = getTerminal()
        let top = terminal.buffer.yDisp
        terminal.buffer.yDisp = row
        defer { terminal.buffer.yDisp = top }
        return terminal.getLine(row: 0)
    }

    @objc private func pinch(_ pinch: UIPinchGestureRecognizer) {
        let size = TerminalFontSize.clamped(font.pointSize * pinch.scale)
        guard pinch.state == .changed, size != font.pointSize else { return }
        pinch.scale = 1
        onPinch(size)
    }
}

/// Answers SwiftTerm's requests. Titles, folders and other content from the computer are ignored.
private final class ShellViewEvents: NSObject, @preconcurrency TerminalViewDelegate,
    UIGestureRecognizerDelegate
{
    private let model: TerminalModel
    private let haptics = UIImpactFeedbackGenerator(style: .light)
    private var lastBell: ContinuousClock.Instant?

    init(model: TerminalModel) {
        self.model = model
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        // The Delete key arrives only here.
        if data.elementsEqual([0x7f]), model.takeModifiers().contains(.alt) {
            model.send(Data([0x1b]))
        }
        model.send(Data(data))
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        (source as? ShellView)?.reportSize()
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        model.followLink(link)
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        model.computerWantsToCopy(content)
    }

    func bell(source: TerminalView) {
        let now = ContinuousClock.now
        if let lastBell, now - lastBell < .seconds(1) { return }
        lastBell = now
        haptics.impactOccurred()
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
