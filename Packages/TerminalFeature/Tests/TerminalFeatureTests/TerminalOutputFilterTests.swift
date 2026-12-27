import Foundation
import Testing

@testable import TerminalFeature

struct TerminalOutputFilterTests {
    private func filter(_ text: String) -> String {
        var filter = TerminalOutputFilter()
        return String(decoding: filter.filter(Data(text.utf8)), as: UTF8.self)
    }

    @Test(arguments: [
        "plain čšž 日本 👩‍💻\r\n",
        "\u{1b}[1;38;2;10;20;30mcolor\u{1b}[0m",
        "\u{1b}[?1049h\u{1b}[2J\u{1b}[H\u{1b}[?25l",
        "\u{1b}[?2004h\u{1b}[?1h\u{1b}=\u{1b}(B\u{1b}7\u{1b}8",
        "\u{1b}[s\u{1b}[u\u{1b}[6n\u{1b}[c",
        "\u{1b}]8;;https://example.com\u{1b}\\link\u{1b}]8;;\u{1b}\\",
        "\u{1b}]52;c;aGk=\u{1b}\\",
        "\u{1b}]11;?\u{1b}\\",
    ])
    func keepsWhatShellsNeed(text: String) {
        #expect(filter(text) == text)
    }

    @Test(arguments: [
        "\u{1b}]0;title\u{07}", "\u{1b}]7;file:///etc\u{07}", "\u{1b}]4;1;red\u{07}", "\u{1b}]11;red\u{07}",
        "\u{1b}]104;-1\u{07}", "\u{1b}]777;notify;a;b\u{07}", "\u{1b}]1337;File=inline=1:AAAA\u{07}",
        "\u{1b}]52;c;?\u{07}", "\u{1b}]8;;https://exämple.com\u{07}",
        "\u{1b}Pq#0;2;0;0;0~\u{1b}\\", "\u{1b}P$q\u{fc}\u{1b}\\", "\u{1b}_Ga=T;AAAA\u{1b}\\",
        "\u{1b}^x\u{1b}\\", "\u{1b}Xx\u{1b}\\", "\u{1b}kname\u{1b}\\",
        "\u{1b}[21t", "\u{1b}[8;5;5t", "\u{1b}[670s", "\u{1b}[?69h", "\u{1b}[?40;3h", "\u{1b}[1;1;1;1;9;9*y",
        "\u{1b}[>1u", "\u{1b}[999999999999999999999A",
    ])
    func dropsWhatReachesOutside(sequence: String) {
        #expect(filter("a\(sequence)b") == "ab")
    }

    @Test func worksTheSameWhenOutputArrivesByteByByte() {
        let text = "a\u{1b}[31mč\u{1b}]0;t\u{07}\u{1b}]8;;https://a.b\u{07}x\u{1b}P1\u{1b}\\\u{1b}[5tz"
        var pieces = TerminalOutputFilter()
        let result = text.utf8.flatMap { pieces.filter(Data([$0])) }
        #expect(String(decoding: result, as: UTF8.self) == filter(text))
    }

    @Test func aSequenceCannotHideInAnother() {
        #expect(filter("\u{1b}]0;x\u{1b}]52;c;?\u{07}b") == "b")
        #expect(filter("\u{1b}[3\u{1b}[21tb") == "b")
        #expect(filter("\u{1b}[3\u{18}b") == "b")
    }

    @Test func doesNotCollectEndlessSequences() {
        #expect(filter("\u{1b}]52;c;" + String(repeating: "A", count: 1_000_000) + "\u{07}b") == "b")
        #expect(filter("\u{1b}[" + String(repeating: "1;", count: 100_000) + "mb") == "b")
    }

    @Test func removesEightBitControlsInsideSequences() {
        var filter = TerminalOutputFilter()
        #expect(filter.filter(Data([0x1b, 0x9d, 0x62])) == [0x62])
        #expect(filter.filter(Data([0x1b, 0x5b, 0x31, 0x90, 0x62])) == [0x62])
    }
}
