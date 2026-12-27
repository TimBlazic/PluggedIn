/// The text size of the terminal in points, kept within what stays usable.
enum TerminalFontSize {
    static let key = "terminal.fontSize"
    static let standard = 13.0
    static let range = 8.0...28.0

    static func clamped(_ size: Double) -> Double {
        guard size.isFinite else { return standard }
        return min(max(size.rounded(), range.lowerBound), range.upperBound)
    }
}
