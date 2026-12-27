import Foundation
import Testing

@testable import TerminalFeature

struct TerminalInputTests {
    private let start = ContinuousClock.now

    @Test func oneTapHoldsForOneKey() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: start)
        #expect(modifiers.take() == .control)
        #expect(modifiers.take() == [])
    }

    @Test func aDoubleTapLocksUntilTheNextTap() {
        var modifiers = StickyModifiers()
        modifiers.tap(.alt, at: start)
        modifiers.tap(.alt, at: start + .milliseconds(200))
        #expect(modifiers.take() == .alt)
        #expect(modifiers.take() == .alt)
        modifiers.tap(.alt, at: start + .seconds(5))
        #expect(modifiers.take() == [])
    }

    @Test func aSlowSecondTapLetsGo() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: start)
        modifiers.tap(.control, at: start + .seconds(1))
        #expect(modifiers.take() == [])
    }

    @Test func modifiersCombine() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: start)
        modifiers.tap(.alt, at: start + .milliseconds(100))
        #expect(modifiers.take() == [.control, .alt])
    }

    @Test func arrowsFollowApplicationCursorMode() {
        let normal = TerminalInputState()
        let application = TerminalInputState(isApplicationCursor: true)
        #expect(TerminalKey.up.bytes(with: [], in: normal) == Array("\u{1b}[A".utf8))
        #expect(TerminalKey.up.bytes(with: [], in: application) == Array("\u{1b}OA".utf8))
        #expect(TerminalKey.left.bytes(with: .alt, in: application) == Array("\u{1b}[1;3D".utf8))
        #expect(TerminalKey.left.bytes(with: [.control, .alt], in: normal) == Array("\u{1b}[1;7D".utf8))
    }

    @Test func aPasteCannotEndItselfOrPressKeys() {
        let bytes = PastedText.bytes("a\u{1b}[201~\u{03}\u{9b}b\r\nc\td", isBracketed: true)
        #expect(String(decoding: bytes, as: UTF8.self) == "\u{1b}[200~a [201~  b\rc\td\u{1b}[201~")
    }

    @Test(arguments: [(2, 8), (13.4, 13), (99, 28), (.nan, 13), (.infinity, 13)])
    func fontSizeStaysUsable(stored: Double, used: Double) {
        #expect(TerminalFontSize.clamped(stored) == used)
    }
}

struct LinkRequestTests {
    @Test func showsWhereAWebAddressReallyLeads() throws {
        let request = try #require(LinkRequest("https://apple.com@evil.example/login"))
        #expect(request.site == "evil.example")
        #expect(request.url != nil)
    }

    @Test func showsLookalikeNamesInTheirEncodedForm() throws {
        let request = try #require(LinkRequest("https://аpple.com/"))
        #expect(request.site?.hasPrefix("xn--") == true)
        #expect(!request.address.contains("а"))
    }

    @Test(arguments: [
        "tel:112", "file:///etc/passwd", "javascript:alert(1)", "pluggedin://x", "https:///a", "x",
    ])
    func opensOnlyWebAddresses(text: String) throws {
        #expect(try #require(LinkRequest(text)).url == nil)
    }

    @Test func refusesControlCharactersAndEndlessAddresses() {
        #expect(LinkRequest("https://a.b/\n") == nil)
        #expect(LinkRequest("") == nil)
        #expect(LinkRequest("https://a.b/" + String(repeating: "a", count: 5000)) == nil)
    }

    @Test func showsHiddenCharacters() throws {
        #expect(try #require(LinkRequest("tel:\u{202e}211")).address == "tel:\\u{202e}211")
    }
}
