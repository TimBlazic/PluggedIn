import Foundation
import SwiftTerm

/// Finds a web address written out in the terminal, also when it runs over several lines.
enum WrittenLink {
    private static let maximumLines = 20

    static func find(
        atColumn column: Int,
        row: Int,
        columns: Int,
        rows: Range<Int>,
        line: (Int) -> BufferLine?
    ) -> String? {
        func isFull(_ row: Int) -> Bool {
            guard rows.contains(row), let last = line(row)?[columns - 1] else { return false }
            return last.width == 0 || !character(of: last).isWhitespace
        }

        var first = row
        while row - first < maximumLines, isFull(first - 1) { first -= 1 }
        var last = row
        while last - row < maximumLines, last + 1 < rows.upperBound, isFull(last) { last += 1 }

        var text = ""
        var tapped: Int?
        for current in first...last {
            guard let line = line(current) else { return nil }
            for index in 0..<columns where line[index].width > 0 {
                if current == row, index <= column { tapped = text.utf16.count }
                text.append(character(of: line[index]))
            }
        }
        guard let tapped else { return nil }
        return address(in: text, atOffset: tapped)
    }

    /// - Parameter offset: Counted in UTF-16 units.
    static func address(in text: String, atOffset offset: Int) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else {
            return nil
        }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches {
            guard NSLocationInRange(offset, match.range), let range = Range(match.range, in: text) else {
                continue
            }
            // Without a scheme, almost any file name looks like an address.
            return text[range].contains("://") ? String(text[range]) : nil
        }
        return nil
    }

    private static func character(of cell: CharData) -> Character {
        let character = cell.getCharacter()
        return character == "\0" ? " " : character
    }
}
