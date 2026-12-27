import PluggedInCore

/// Key combinations the phone can't type, or that iOS keeps for itself.
struct Shortcut: Identifiable {
    var name: String
    var keys: [ScreenKey]

    var id: String { name }

    /// The ones that aren't in ``DesktopShortcuts``.
    static func others(for platform: HostPlatform) -> [Shortcut] {
        switch platform {
        case .macOS:
            [
                Shortcut(name: "Force quit", keys: [.command, .option, .escape]),
                Shortcut(name: "Lock screen", keys: [.control, .command, .character("q")]),
            ]
        case .windows:
            [
                Shortcut(name: "Ctrl+Alt+Delete", keys: [.control, .option, .forwardDelete]),
                Shortcut(name: "Task Manager", keys: [.control, .shift, .escape]),
                Shortcut(name: "Close window", keys: [.option, .function(4)]),
            ]
        case .linux:
            [
                Shortcut(name: "Ctrl+Alt+Delete", keys: [.control, .option, .forwardDelete]),
                Shortcut(name: "Close window", keys: [.option, .function(4)]),
            ]
        }
    }
}
