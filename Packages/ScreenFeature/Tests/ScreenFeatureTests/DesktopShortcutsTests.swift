import CoreGraphics
import PluggedInCore
import Testing

@testable import ScreenFeature

struct DesktopShortcutsTests {
    @Test func followsTheFingers() {
        let desktop = DesktopShortcuts(for: .macOS)
        #expect(desktop.shortcut(forSwipe: CGVector(dx: -50, dy: 10)).keys == [.control, .right])
        #expect(desktop.shortcut(forSwipe: CGVector(dx: 50, dy: -10)).keys == [.control, .left])
        #expect(desktop.shortcut(forSwipe: CGVector(dx: 10, dy: -50)).keys == [.control, .up])
        #expect(desktop.shortcut(forSwipe: CGVector(dx: 10, dy: 50)).keys == [.control, .down])
    }
}
