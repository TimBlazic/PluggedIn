import Observation
import PluggedInCore

/// Turns the phone's keyboard, the extra keys and a hardware keyboard into the computer's keys.
@MainActor
@Observable
final class KeyboardInput {
    static let modifiers: [ScreenKey] = [.control, .option, .shift, .command]

    /// Modifiers picked on the screen. They apply to the next key or click, so none can stay held by mistake.
    private(set) var picked: Set<ScreenKey> = []

    @ObservationIgnored private let platform: HostPlatform
    @ObservationIgnored private let send: (ScreenInput) -> Void
    /// Hardware keys that are down, with what was sent for them.
    @ObservationIgnored private var held: [HardwareKey.Code: ScreenKey] = [:]

    init(platform: HostPlatform, send: @escaping (ScreenInput) -> Void) {
        self.platform = platform
        self.send = send
    }

    // MARK: On the screen

    func toggle(_ modifier: ScreenKey) {
        if picked.remove(modifier) == nil { picked.insert(modifier) }
    }

    /// Text from the phone's keyboard.
    func type(_ text: String) {
        if text == "\n" { return tap(.returnKey) }
        if text == "\t" { return tap(.tab) }
        guard !picked.isEmpty, text.count == 1, let character = text.first else {
            picked = []
            return send(.text(text))
        }
        if picked == [.shift] {
            picked = []
            return send(.text(text.uppercased()))
        }
        tap(.character(character.lowercased().first ?? character))
    }

    func tap(_ key: ScreenKey) {
        pressPicked()
        send(.key(key, isDown: true))
        send(.key(key, isDown: false))
        releasePicked()
    }

    func perform(_ shortcut: [ScreenKey]) {
        picked = []
        for key in shortcut { send(.key(key, isDown: true)) }
        for key in shortcut.reversed() { send(.key(key, isDown: false)) }
    }

    func pressPicked() {
        for modifier in Self.modifiers where picked.contains(modifier) {
            send(.key(modifier, isDown: true))
        }
    }

    func releasePicked() {
        for modifier in Self.modifiers.reversed() where picked.contains(modifier) {
            send(.key(modifier, isDown: false))
        }
        picked = []
    }

    // MARK: Hardware keyboard

    func press(_ key: HardwareKey) {
        guard held[key.code] == nil else { return }
        if let screenKey = key.screenKey {
            return hold(screenKey, for: key.code)
        }
        guard let character = key.plainCharacters.first else { return }
        let composes = key.isOptionDown && !isRealOption(key)
        if key.isControlDown || key.isCommandDown || (key.isOptionDown && !composes) {
            return hold(.character(character.lowercased().first ?? character), for: key.code)
        }
        guard !key.characters.isEmpty else { return }
        // Option already did its work on the phone. The computer would apply it a second time.
        let options = composes ? held.values.count { $0 == .option } : 0
        if options > 0 { send(.key(.option, isDown: false)) }
        send(.text(key.characters))
        if options > 0 { send(.key(.option, isDown: true)) }
    }

    func release(_ code: HardwareKey.Code) {
        guard let key = held.removeValue(forKey: code), !held.values.contains(key) else { return }
        send(.key(key, isDown: false))
    }

    /// Lets go of everything, for when the keyboard's next events go elsewhere.
    func releaseAll() {
        for code in held.keys { release(code) }
        picked = []
    }

    private func hold(_ key: ScreenKey, for code: HardwareKey.Code) {
        let isAlreadyDown = held.values.contains(key)
        held[code] = key
        if !isAlreadyDown { send(.key(key, isDown: true)) }
    }

    /// Elsewhere than on a Mac, the left Alt key opens menus and only the right one writes characters.
    private func isRealOption(_ key: HardwareKey) -> Bool {
        platform != .macOS && held[.leftOption] != nil
    }
}
