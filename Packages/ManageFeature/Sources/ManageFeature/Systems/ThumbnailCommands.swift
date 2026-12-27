import PluggedInCore

extension SystemAdapter {
    /// Makes the computer draw a small PNG of a file. `nil` if it has no tool for that.
    func thumbnailCommand(for file: RemotePath, pixels: Int) -> RemoteCommand? { nil }
}

extension MacAdapter {
    /// Uses Quick Look, as the Finder does. It never finishes for a file it can't draw, so it gets a time limit.
    /// A file that is only in iCloud is left alone, because reading it would download it.
    func thumbnailCommand(for file: RemotePath, pixels: Int) -> RemoteCommand? {
        RemoteCommand(
            script: UnixScripts.prelude + """
                file=\(ShellQuoting.posix(file.description))
                case $(stat -L -f %Sf "$file") in *dataless*) exit 0 ;; esac
                folder=$(mktemp -d) || exit 0
                trap 'rm -rf "$folder"' EXIT
                perl -e 'alarm 5; exec @ARGV' qlmanage -t -s \(pixels) -o "$folder" "$file" >/dev/null 2>&1 </dev/null
                cat "$folder"/*.png 2>/dev/null
                exit 0
                """,
            timeout: .seconds(15)
        )
    }
}
