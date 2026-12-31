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

    /// The command goes through standard input on Mac and Linux, because every account there can see the
    /// arguments of a running program, and the command may hold a password.
    var remoteCommand: RemoteCommand {
        var command: RemoteCommand
        switch platform {
        case .macOS, .linux:
            command = .script(Self.launcher)
            command.standardInput = Secret(posix)
        case .windows:
            command = .script(powerShell)
        }
        command.timeout = .seconds(60 * 60)
        command.maximumOutputBytes = 1024 * 1024
        return command
    }

    /// Splits what the computer printed into the command's own output and the folder.
    func read(_ printed: String) -> (output: String, folder: String?) {
        guard let found = printed.range(of: mark, options: .backwards) else { return (printed, nil) }
        let end = printed[found.upperBound...].prefix { !$0.isNewline }
        let folder = end.isEmpty ? nil : String(end)
        return (String(printed[..<found.lowerBound]), folder)
    }

    /// Uses the owner's own shell as a login shell, because only that one knows where their programs are.
    /// The shell reads the script from descriptor 9, so that neither the owner's profile nor the command can.
    private static let launcher = """
        case "${SHELL##*/}" in zsh|bash) shell=$SHELL ;; *) shell=/bin/sh ;; esac
        exec "$shell" -lc 'eval "$(cat <&9)"' 9<&0 2>&1 </dev/null
        """

    /// When the folder is gone, the command doesn't run somewhere else instead.
    private var posix: String {
        let enter = folder.map { "cd -- \(ShellQuoting.posix($0)) || exit\n" } ?? ""
        return "exec 9<&-\ntrap 'printf \"\\n%s%s\\n\" \(mark) \"$PWD\"' EXIT\n\(enter)\(command)\n"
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
