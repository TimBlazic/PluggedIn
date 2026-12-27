import CoreGraphics
import PluggedInCore

/// The ways to get around the computer's desktop: swipes with three fingers, and buttons for the same.
struct DesktopShortcuts {
    /// The desktops on the left and on the right.
    let previous: Shortcut
    let next: Shortcut
    /// Every open window, such as Mission Control.
    let overview: Shortcut
    /// What swiping down does.
    let windows: Shortcut
    let search: Shortcut
    let switchApps: Shortcut

    init(for platform: HostPlatform) {
        switch platform {
        case .macOS:
            previous = Shortcut(name: "Space on the left", keys: [.control, .left])
            next = Shortcut(name: "Space on the right", keys: [.control, .right])
            overview = Shortcut(name: "Mission Control", keys: [.control, .up])
            windows = Shortcut(name: "App windows", keys: [.control, .down])
            search = Shortcut(name: "Spotlight", keys: [.command, .character(" ")])
            switchApps = Shortcut(name: "Switch apps", keys: [.command, .tab])
        case .windows:
            previous = Shortcut(name: "Desktop on the left", keys: [.control, .command, .left])
            next = Shortcut(name: "Desktop on the right", keys: [.control, .command, .right])
            overview = Shortcut(name: "Task View", keys: [.command, .tab])
            windows = Shortcut(name: "Show desktop", keys: [.command, .character("d")])
            search = Shortcut(name: "Start menu", keys: [.command])
            switchApps = Shortcut(name: "Switch apps", keys: [.option, .tab])
        case .linux:
            previous = Shortcut(name: "Workspace on the left", keys: [.control, .option, .left])
            next = Shortcut(name: "Workspace on the right", keys: [.control, .option, .right])
            overview = Shortcut(name: "Activities", keys: [.command])
            windows = Shortcut(name: "Show desktop", keys: [.command, .character("d")])
            search = Shortcut(name: "Show apps", keys: [.command, .character("a")])
            switchApps = Shortcut(name: "Switch apps", keys: [.option, .tab])
        }
    }

    /// The desktops follow the fingers, so swiping left shows the one on the right.
    func shortcut(forSwipe movement: CGVector) -> Shortcut {
        if abs(movement.dx) > abs(movement.dy) {
            movement.dx < 0 ? next : previous
        } else {
            movement.dy < 0 ? overview : windows
        }
    }
}
