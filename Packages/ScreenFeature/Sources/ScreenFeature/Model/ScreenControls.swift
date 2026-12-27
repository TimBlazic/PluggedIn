import Observation
import PluggedInCore

/// Everything the owner uses while connected: the picture, the pointer and the keyboard.
@MainActor
@Observable
final class ScreenControls {
    let pointer: PointerInput
    let keyboard: KeyboardInput
    let desktop: DesktopShortcuts
    private(set) var frame: ScreenFrame

    /// Runs for every change in the picture. It isn't observed, because that happens many times a second.
    @ObservationIgnored var onNewContent: () -> Void = {}

    init(frame: ScreenFrame, platform: HostPlatform, send: @escaping (ScreenInput) -> Void) {
        self.frame = frame
        desktop = DesktopShortcuts(for: platform)
        pointer = PointerInput(screenSize: frame.size, platform: platform, send: send)
        keyboard = KeyboardInput(platform: platform, send: send)
        pointer.willPress = { [keyboard] in keyboard.pressPicked() }
        pointer.didRelease = { [keyboard] in keyboard.releasePicked() }
    }

    func perform(_ shortcut: Shortcut) {
        pointer.stopGliding()
        keyboard.perform(shortcut.keys)
    }

    func show(_ frame: ScreenFrame) {
        self.frame = frame
        pointer.screenSizeChanged(to: frame.size)
    }
}
