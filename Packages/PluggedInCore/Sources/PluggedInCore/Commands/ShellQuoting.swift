import Foundation

/// Turns text into a single literal argument for a shell.
public enum ShellQuoting {
    /// Quotes for `sh`, `bash`, `zsh` and `fish`.
    ///
    /// Backslashes go outside the quotes because `fish` treats them as escapes inside.
    public static func posix(_ text: String) -> String {
        var quoted = "'"
        for character in text.unicodeScalars {
            switch character {
            case "'": quoted += #"'\''"#
            case "\\": quoted += #"'\\'"#
            default: quoted.unicodeScalars.append(character)
            }
        }
        return quoted + "'"
    }

    /// Quotes for PowerShell, which also ends a string at any of the typographic single quotes.
    public static func powerShell(_ text: String) -> String {
        var quoted = "'"
        for character in text.unicodeScalars {
            if "'\u{2018}\u{2019}\u{201A}\u{201B}".unicodeScalars.contains(character) {
                quoted.unicodeScalars.append(character)
            }
            quoted.unicodeScalars.append(character)
        }
        return quoted + "'"
    }
}
