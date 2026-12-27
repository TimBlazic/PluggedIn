import Foundation

/// Turns what a command printed into text without the codes only a terminal understands.
enum PlainOutput {
    static func text(_ printed: String) -> String {
        let escape = #/\u{1B}(?:\[[0-?]*[ -\/]*[@-~]|\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\)?|[@-Z\\-_])/#
        let lines = printed.replacing("\r\n", with: "\n").replacing(escape, with: "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                // A progress bar returns to the start of the line and writes over it.
                let last = line.split(separator: "\r").last ?? ""
                return String(String.UnicodeScalarView(last.unicodeScalars.filter(isShown)))
            }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    private static func isShown(_ character: Unicode.Scalar) -> Bool {
        character == "\t" || character.properties.generalCategory != .control
    }
}
