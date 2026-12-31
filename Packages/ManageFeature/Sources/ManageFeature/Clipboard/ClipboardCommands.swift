import PluggedInCore

/// Reads and replaces the text on a computer's clipboard. The text only travels through standard input and
/// output, because other users of the computer can see a command's arguments.
struct ClipboardCommands {
    static let maximumLength = 1024 * 1024
    /// What the scripts exit with when the computer has no program for its clipboard.
    static let missingToolStatus = 69

    let read: RemoteCommand
    private let writeScript: String

    init(read: String, write: String) {
        self.read = RemoteCommand(
            .script(UnixScripts.prelude + read),
            maximumOutputBytes: Self.maximumLength
        )
        writeScript = UnixScripts.prelude + write
    }

    func write(_ text: String) -> RemoteCommand {
        RemoteCommand(script: writeScript, standardInput: Secret(text))
    }
}

extension MacAdapter {
    /// Without a UTF-8 locale both tools replace every letter outside ASCII.
    var clipboard: ClipboardCommands? {
        ClipboardCommands(read: "LC_ALL=en_US.UTF-8 pbpaste", write: "LC_ALL=en_US.UTF-8 pbcopy")
    }
}

extension LinuxAdapter {
    var clipboard: ClipboardCommands? {
        ClipboardCommands(
            read: Self.findDesktop + """
                if [ -n "$WAYLAND_DISPLAY" ] && command -v wl-paste >/dev/null 2>&1; then
                    wl-paste --no-newline --type text
                elif [ -n "$DISPLAY" ] && command -v xclip >/dev/null 2>&1; then
                    xclip -selection clipboard -out
                else exit \(ClipboardCommands.missingToolStatus)
                fi
                """,
            // Both tools stay behind to serve the text, so they mustn't hold the connection open.
            write: Self.findDesktop + """
                if [ -n "$WAYLAND_DISPLAY" ] && command -v wl-copy >/dev/null 2>&1; then
                    wl-copy --type text/plain >/dev/null 2>&1
                elif [ -n "$DISPLAY" ] && command -v xclip >/dev/null 2>&1; then
                    xclip -selection clipboard -in >/dev/null 2>&1
                else exit \(ClipboardCommands.missingToolStatus)
                fi
                """
        )
    }

    /// An SSH session doesn't know about the desktop, but the desktop tells systemd.
    private static let findDesktop = """
        export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
        for setting in $(systemctl --user show-environment 2>/dev/null </dev/null |
            grep -E '^(DISPLAY|WAYLAND_DISPLAY|XAUTHORITY)=[A-Za-z0-9:._/-]+$'); do
            export "$setting"
        done

        """
}
