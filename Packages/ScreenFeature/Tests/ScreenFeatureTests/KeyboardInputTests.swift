import PluggedInCore
import Testing

@testable import ScreenFeature

@MainActor
struct KeyboardInputTests {
    private final class Sent {
        var inputs: [ScreenInput] = []
    }

    private let sent = Sent()

    private func keyboard(_ platform: HostPlatform = .macOS) -> KeyboardInput {
        KeyboardInput(platform: platform) { [sent] in sent.inputs.append($0) }
    }

    @Test func sendsTextAsText() {
        let keyboard = keyboard()
        for text in ["č", "👍🏽", "\n"] { keyboard.type(text) }
        #expect(
            sent.inputs == [
                .text("č"), .text("👍🏽"), .key(.returnKey, isDown: true), .key(.returnKey, isDown: false),
            ]
        )
    }

    @Test func pickedModifiersApplyOnce() {
        let keyboard = keyboard()
        keyboard.toggle(.command)
        keyboard.toggle(.shift)
        keyboard.type("C")
        #expect(
            sent.inputs == [
                .key(.shift, isDown: true), .key(.command, isDown: true),
                .key(.character("c"), isDown: true), .key(.character("c"), isDown: false),
                .key(.command, isDown: false), .key(.shift, isDown: false),
            ]
        )
        sent.inputs = []
        keyboard.type("c")
        #expect(sent.inputs == [.text("c")])
    }

    @Test func pickedShiftAloneWritesACapital() {
        let keyboard = keyboard()
        keyboard.toggle(.shift)
        keyboard.type("š")
        #expect(sent.inputs == [.text("Š")])
    }

    @Test func shortcutsReleaseInReverse() {
        keyboard().perform([.control, .option, .forwardDelete])
        #expect(
            sent.inputs == [
                .key(.control, isDown: true), .key(.option, isDown: true), .key(.forwardDelete, isDown: true),
                .key(.forwardDelete, isDown: false), .key(.option, isDown: false),
                .key(.control, isDown: false),
            ]
        )
    }

    @Test func hardwareShortcutHoldsRealKeys() {
        let keyboard = keyboard()
        keyboard.press(HardwareKey(code: .keyboardLeftGUI, isCommandDown: true))
        keyboard.press(
            HardwareKey(code: .keyboardC, characters: "c", plainCharacters: "c", isCommandDown: true)
        )
        // iOS may forget to report the letter's release before the modifier's.
        keyboard.release(.keyboardLeftGUI)
        keyboard.release(.keyboardC)
        #expect(
            sent.inputs == [
                .key(.command, isDown: true), .key(.character("c"), isDown: true),
                .key(.command, isDown: false), .key(.character("c"), isDown: false),
            ]
        )
    }

    @Test func optionCharactersDoNotReachTheComputerTwice() {
        let keyboard = keyboard()
        keyboard.press(HardwareKey(code: .keyboardLeftAlt, isOptionDown: true))
        keyboard.press(
            HardwareKey(code: .keyboard2, characters: "€", plainCharacters: "2", isOptionDown: true)
        )
        #expect(
            sent.inputs == [
                .key(.option, isDown: true), .key(.option, isDown: false), .text("€"),
                .key(.option, isDown: true),
            ]
        )
    }

    @Test func leftAltOpensMenusOnWindows() {
        let keyboard = keyboard(.windows)
        let f = HardwareKey(code: .keyboardF, characters: "ƒ", plainCharacters: "f", isOptionDown: true)
        keyboard.press(HardwareKey(code: .keyboardLeftAlt, isOptionDown: true))
        keyboard.press(f)
        #expect(sent.inputs == [.key(.option, isDown: true), .key(.character("f"), isDown: true)])

        keyboard.releaseAll()
        keyboard.press(HardwareKey(code: .keyboardRightAlt, isOptionDown: true))
        keyboard.press(f)
        #expect(sent.inputs.contains(.text("ƒ")))
    }

    @Test func letsGoOfEverything() {
        let keyboard = keyboard()
        keyboard.press(HardwareKey(code: .keyboardLeftShift))
        keyboard.press(HardwareKey(code: .keyboardRightShift))
        keyboard.press(HardwareKey(code: .keyboardUpArrow))
        keyboard.toggle(.control)
        sent.inputs = []
        keyboard.releaseAll()
        #expect(Set(sent.inputs) == [.key(.shift, isDown: false), .key(.up, isDown: false)])
        #expect(sent.inputs.count == 2)
        #expect(keyboard.picked.isEmpty)
    }

    @Test func recognizesFunctionKeys() {
        #expect(HardwareKey(code: .keyboardF1).screenKey == .function(1))
        #expect(HardwareKey(code: .keyboardF12).screenKey == .function(12))
        #expect(HardwareKey(code: .keyboardA).screenKey == nil)
    }
}
