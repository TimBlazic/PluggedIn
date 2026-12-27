import Foundation
import PluggedInCore

/// Runs one command in a folder and tells in which folder it ended, so that `cd` works between commands.
struct CommandScript {
    let command: String
    /// `nil` is the owner's home folder.
    let folder: String?
    let platform: HostPlatform
    /// Comes before the folder in the output. Random, so that the command can't print it by accident.
    let mark = "folder-\(UUID().uuidString):"

    var text: String {
        switch platform {
        case .macOS, .linux: posix
        case .windows: powerShell
        }
    }

    /// Splits what the computer printed into the command's own output and the folder.
    func read(_ printed: String) -> (output: String, folder: String?) {
        guard let found = printed.range(of: mark, options: .backwards) else { return (printed, nil) }
        let end = printed[found.upperBound...].prefix { !$0.isNewline }
        let folder = end.isEmpty ? nil : String(end)
        return (String(printed[..<found.lowerBound]), folder)
    }

    /// Uses the owner's own shell as a login shell, because only that one knows where their programs are.
    /// When the folder is gone, the command doesn't run somewhere else instead.
    private var posix: String {
        let enter = folder.map { "cd -- \(ShellQuoting.posix($0)) || exit\n" } ?? ""
        let script = "trap 'printf \"\\n%s%s\\n\" \(mark) \"$PWD\"' EXIT\n\(enter)\(command)"
        return """
            case "${SHELL##*/}" in zsh|bash) shell=$SHELL ;; *) shell=/bin/sh ;; esac
            exec "$shell" -lc \(ShellQuoting.posix(script)) 2>&1 </dev/null
            """
    }

    private var powerShell: String {
        let enter =
            folder.map {
                "try{Set-Location -LiteralPath \(ShellQuoting.powerShell($0)) -ErrorAction Stop}"
                    + "catch{\"$_\";\"\(mark)$HOME\";exit 1}\n"
            } ?? ""
        return """
            \(enter)& {
            \(command)
            } 2>&1 | Out-String -Stream -Width 120
            $status = if ($LASTEXITCODE) { $LASTEXITCODE } else { 0 }
            "\(mark)$((Get-Location).ProviderPath)"
            exit $status
            """
    }
}
