import Testing

@testable import RDPEngine

struct ClipboardTextTests {
    @Test func usesWindowsLineEndings() {
        #expect(ClipboardText.encode("a\nč") == [0x61, 0, 0x0D, 0, 0x0A, 0, 0x0D, 0x01])
        #expect(ClipboardText.encode("a\r\nb") == ClipboardText.encode("a\nb"))
    }

    @Test func decodesUpToTheTerminator() {
        #expect(ClipboardText.decode([0x61, 0, 0x0D, 0, 0x0A, 0, 0x62, 0, 0, 0, 0x63, 0]) == "a\nb")
    }

    @Test func survivesBrokenText() {
        #expect(ClipboardText.decode([0x61]).isEmpty)
        #expect(ClipboardText.decode([0x3D, 0xD8]) == "\u{FFFD}")
    }
}
