import Foundation

/// Makes text from a computer safe to show. Control characters can hide text, and direction marks can make
/// `exe.txt` out of `txt.exe`.
enum DisplayText {
    static func line(_ text: String, limit: Int = 300) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(limit) {
            result.append(isHidden(scalar) ? "\u{FFFD}" : scalar)
        }
        return String(result)
    }

    /// Keeps line breaks and tabs, drops terminal colors and other control sequences.
    static func block(_ text: String) -> String {
        let plain =
            text
            .replacing(#/\u{1B}\[[0-9;:?<=>]*[ -\/]*[@-~]/#, with: "")
            .replacing(#/\u{1B}\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\)/#, with: "")
        var result = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in plain.unicodeScalars {
            switch scalar {
            case "\t": result.append(scalar)
            case "\r": result.append("\n")
            case "\n": if previous != "\r" { result.append(scalar) }
            case _ where !isHidden(scalar): result.append(scalar)
            default: break
            }
            previous = scalar
        }
        return String(result)
    }

    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        default: scalar.properties.isBidiControl
        }
    }
}
