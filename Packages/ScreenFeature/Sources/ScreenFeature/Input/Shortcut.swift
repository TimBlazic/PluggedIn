import PluggedInCore

/// Key combinations the phone can't type, or that iOS keeps for itself.
struct Shortcut: Identifiable {
    var name: String
    var keys: [ScreenKey]

    var id: String { name }

    static func all(for platform: HostPlatform) -> [Shortcut] {
        switch platform {
        case .macOS:
            [
                Shortcut(name: "Spotlight", keys: [.command, .character(" ")]),
                Shortcut(name: "Switch apps", keys: [.command, .tab]),
                Shortcut(name: "Mission Control", keys: [.control, .up]),
                Shortcut(name: "Force quit", keys: [.command, .option, .escape]),
                Shortcut(name: "Lock screen", keys: [.control, .command, .character("q")]),
            ]
        case .windows:
            [
                Shortcut(name: "Ctrl+Alt+Delete", keys: [.control, .option, .forwardDelete]),
                Shortcut(name: "Task Manager", keys: [.control, .shift, .escape]),
                Shortcut(name: "Switch apps", keys: [.option, .tab]),
                Shortcut(name: "Show desktop", keys: [.command, .character("d")]),
                Shortcut(name: "Close window", keys: [.option, .function(4)]),
                Shortcut(name: "Start menu", keys: [.command]),
            ]
        case .linux:
            [
                Shortcut(name: "Ctrl+Alt+Delete", keys: [.control, .option, .forwardDelete]),
                Shortcut(name: "Switch apps", keys: [.option, .tab]),
                Shortcut(name: "Close window", keys: [.option, .function(4)]),
                Shortcut(name: "Activities", keys: [.command]),
            ]
        }
    }
}
