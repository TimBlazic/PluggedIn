import Foundation
import PluggedInCore

/// A terminal that lives on the computer instead of in the connection, so what runs in it survives the app closing.
///
/// It uses a program the computer already has. The app's terminal and its settings are in a folder of their own,
/// away from sessions the owner started there.
struct KeptTerminal: Equatable {
    enum Keeper: String, CaseIterable {
        case screen
        case tmux
    }

    let keeper: Keeper

    /// Asks which program can keep a terminal. `nil` if there is none, as on Windows.
    static func find(on host: Host, over session: any HostSession) async throws -> KeptTerminal? {
        // Every Mac has screen. On Linux tmux passes more colors and clipboard requests along.
        let candidates: [Keeper]
        switch host.platform {
        case .macOS: candidates = [.screen]
        case .linux: candidates = [.tmux, .screen]
        case .windows: return nil
        }
        do {
            let result = try await session.run(.script(finding(candidates)))
            let answer = result.outputText.split(whereSeparator: \.isNewline).last
            return answer.flatMap { Keeper(rawValue: String($0)) }.map(KeptTerminal.init)
        } catch HostConnectionError.channelRefused {
            return nil
        }
    }

    /// Goes on with the terminal, or starts one.
    var attachCommand: RemoteCommand { .script(Self.preparation + attaching) }

    /// Ends the terminal and what runs in it.
    var endCommand: RemoteCommand {
        switch keeper {
        case .screen:
            // Like attaching, this may need a second try right after a connection was lost.
            .script(
                Self.preparation + """
                    for attempt in 1 2 3; do
                        screen -ls | grep -q '\\.\(Self.name)[[:space:]]' || exit 0
                        screen -S \(Self.name) -X quit >/dev/null
                        sleep 1
                    done
                    """
            )
        case .tmux: .script(Self.preparation + "tmux -S \"$folder/tmux\" kill-session -t \(Self.name)")
        }
    }

    /// Prints the process id of the terminal's shell, or nothing if there is no terminal.
    var shellFinder: String {
        switch keeper {
        case .screen:
            // A Mac puts a login program between screen and the shell.
            """
            child() { ps -A -o pid= -o ppid= | awk -v parent="$1" '$2 == parent { print $1; exit }'; }
            server=$(screen -ls | sed -n 's/^[[:space:]]*\\([0-9]*\\)\\.\(Self.name)[[:space:]].*/\\1/p' | head -n 1)
            shell=
            [ -z "$server" ] || shell=$(child "$server")
            case $(ps -o comm= -p "${shell:-0}") in login|*/login) shell=$(child "$shell") ;; esac

            """
        case .tmux:
            """
            shell=$(tmux -S "$folder/tmux" list-panes -t \(Self.name) -F '#{pane_pid}' 2>/dev/null | head -n 1)

            """
        }
    }

    static let name = "terminal"

    /// The sockets are in the home folder, because Macs clean up their temporary folders after a few days.
    static let preparation = """
        umask 077
        folder="$HOME/.pluggedin"
        export SCREENDIR="$folder"

        """

    /// Prefers the program that already keeps a terminal, in case another one was installed since.
    private static func finding(_ candidates: [Keeper]) -> String {
        let running = candidates.map { keeper in
            switch keeper {
            case .screen: "screen -ls 2>/dev/null | grep -q '\\.\(name)[[:space:]]' && echo screen && exit"
            case .tmux: "tmux -S \"$folder/tmux\" has-session -t \(name) 2>/dev/null && echo tmux && exit"
            }
        }
        let installed = candidates.map {
            "command -v \($0.rawValue) >/dev/null && echo \($0.rawValue) && exit"
        }
        return """
            \(preparation)mkdir -p "$folder" && chmod 700 "$folder" || exit
            \((running + installed).joined(separator: "\n"))
            """
    }

    private var attaching: String {
        switch keeper {
        case .screen:
            // Screen draws nothing when it is asked again before it noticed that the last connection is gone.
            """
            printf %s \(ShellQuoting.posix(Self.screenSettings)) > "$folder/screenrc"
            if screen -ls | grep -q '\\.\(Self.name)[[:space:]]'; then
                screen -S \(Self.name) -d >/dev/null 2>&1
                sleep 1
            fi
            exec screen -U -c "$folder/screenrc" -D -R -S \(Self.name)
            """
        case .tmux:
            """
            printf %s \(ShellQuoting.posix(Self.tmuxSettings)) > "$folder/tmux.conf"
            exec tmux -u -S "$folder/tmux" -f "$folder/tmux.conf" new-session -A -D -s \(Self.name)
            """
        }
    }

    /// No key reaches screen itself, and what scrolls away goes to the phone's own history.
    private static let screenSettings = """
        startup_message off
        vbell off
        defutf8 on
        defscrollback 5000
        term screen-256color
        termcapinfo xterm* ti@:te@
        escape ""
        defescape ""
        unsetenv SCREENDIR
        shell -$SHELL

        """

    private static let tmuxSettings = """
        unbind-key -a
        set -g prefix None
        set -g status off
        set -g history-limit 5000
        set -g default-terminal screen-256color
        set -ga terminal-overrides ",xterm*:smcup@:rmcup@"
        set -s escape-time 10
        set -s set-clipboard on

        """
}
