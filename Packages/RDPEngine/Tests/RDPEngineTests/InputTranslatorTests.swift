import PluggedInCore
import Testing

@testable import RDPEngine

struct InputTranslatorTests {
    private var translator = InputTranslator()
    private let point = ScreenPoint(x: 10, y: 20)

    @Test mutating func sendsAClickAsMoveDownAndUp() {
        #expect(
            translator.messages(for: .pointer(point, buttons: .primary)) == [
                .pointer(flags: 0x0800, x: 10, y: 20), .pointer(flags: 0x9000, x: 10, y: 20),
            ]
        )
        #expect(
            translator.messages(for: .pointer(point, buttons: [])) == [.pointer(flags: 0x1000, x: 10, y: 20)]
        )
    }

    @Test mutating func scrollsDownWithNegativeWheelSteps() {
        _ = translator.messages(for: .pointer(point, buttons: []))
        #expect(
            translator.messages(for: .scroll(at: point, horizontal: 0, vertical: 2))
                == Array(repeating: .pointer(flags: 0x0200 | 0x0188, x: 10, y: 20), count: 2)
        )
        #expect(
            translator.messages(for: .scroll(at: point, horizontal: 0, vertical: -1))
                == [.pointer(flags: 0x0200 | 0x0078, x: 10, y: 20)]
        )
        #expect(
            translator.messages(for: .scroll(at: point, horizontal: 1, vertical: 0))
                == [.pointer(flags: 0x0400 | 0x0078, x: 10, y: 20)]
        )
    }

    @Test mutating func limitsHugeScrolls() {
        _ = translator.messages(for: .pointer(point, buttons: []))
        #expect(translator.messages(for: .scroll(at: point, horizontal: 0, vertical: .min)).count == 50)
    }

    @Test(arguments: [
        (ScreenKey.character("a"), 0x1E), (.character("A"), 0x1E), (.character("0"), 0x0B),
        (.character("/"), 0x35), (.character("\\"), 0x2B), (.character("`"), 0x29), (.character(" "), 0x39),
        (.function(1), 0x3B), (.function(11), 0x57), (.function(24), 0x76), (.left, 0x14B),
        (.command, 0x15B), (.forwardDelete, 0x153),
    ])
    mutating func sendsKeysAsScancodes(key: ScreenKey, code: Int) {
        #expect(
            translator.messages(for: .key(key, isDown: true)) == [.scancode(UInt32(code), isDown: true)]
        )
    }

    @Test mutating func sendsOtherCharactersAsUnicode() {
        #expect(
            translator.messages(for: .key(.character("č"), isDown: true)) == [.unicode(0x010D, isDown: true)]
        )
        #expect(translator.messages(for: .key(.function(99), isDown: true)).isEmpty)
    }

    @Test mutating func typesTextWithRealReturnKeys() {
        #expect(
            translator.messages(for: .text("š\n")) == [
                .unicode(0x0161, isDown: true), .unicode(0x0161, isDown: false),
                .scancode(0x1C, isDown: true), .scancode(0x1C, isDown: false),
            ]
        )
        #expect(translator.messages(for: .text("😀")).count == 4)
    }

    @Test mutating func releasesWhatIsHeld() {
        _ = translator.messages(for: .key(.control, isDown: true))
        _ = translator.messages(for: .key(.shift, isDown: true))
        _ = translator.messages(for: .key(.shift, isDown: false))
        _ = translator.messages(for: .pointer(point, buttons: .secondary))
        #expect(
            translator.releaseAll() == [
                .scancode(0x1D, isDown: false), .pointer(flags: 0x2000, x: 10, y: 20),
            ]
        )
        #expect(translator.releaseAll().isEmpty)
    }
}
