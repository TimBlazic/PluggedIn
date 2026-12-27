import Foundation
import PluggedInCore
import SwiftTerm
import Testing
import UIKit

@testable import TerminalFeature

/// Runs hostile output and input through the real terminal view.
@MainActor
struct ShellViewTests {
    private let connector = ScriptedConnector()
    private let model: TerminalModel
    private let view: ShellView

    init() {
        model = TerminalModel(host: Host.samples[0], connector: connector)
        view = ShellView(model: model, fontSize: 13)
        model.surface = view
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        view.layoutIfNeeded()
    }

    private func shell() async throws -> ScriptedShell {
        try await eventually { model.phase == .connected }
        return try #require(connector.shells.last)
    }

    private var screen: String {
        String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self)
    }

    private func shown(_ text: String) async throws {
        try await eventually { screen.contains(text) }
    }

    private func center(column: Int, row: Int) -> CGPoint {
        let width = "W".size(withAttributes: [.font: view.font]).width
        let height = view.contentSize.height / CGFloat(max(view.getTerminal().rows, 1))
        return CGPoint(x: (CGFloat(column) + 0.5) * width, y: (CGFloat(row) + 0.5) * height)
    }

    @Test func opensTheShellWithTheSizeOnScreenAndFollowsTheFont() async throws {
        let shell = try await shell()
        let first = try #require(shell.sizes.first)
        #expect(first.columns == view.getTerminal().cols && first.rows == view.getTerminal().rows)
        #expect(first.columns > 20)

        view.font = ShellView.font(ofSize: 26)

        try await eventually { shell.sizes.count > 1 }
        #expect(try #require(shell.sizes.last).columns < first.columns)
    }

    @Test func stickyModifiersApplyToTypedText() async throws {
        let shell = try await shell()
        model.tap(.control)
        view.insertText("c")
        view.insertText("c")
        model.tap(.alt)
        view.insertText("b")
        model.tap(.alt)
        view.deleteBackward()
        try await eventually { shell.input == "\u{03}c\u{1b}b\u{1b}\u{7f}" }
    }

    @Test func aProgramSwitchesTheArrowsAndPasting() async throws {
        let shell = try await shell()
        shell.print("\u{1b}[?1h\u{1b}[?2004hready")
        try await shown("ready")
        #expect(view.inputState == TerminalInputState(isApplicationCursor: true, isBracketedPaste: true))
    }

    @Test func resettingKeepsTheTextAndUndoesTheModes() async throws {
        let shell = try await shell()
        shell.print("history\r\n\u{1b}[?1049h\u{1b}[?1h\u{1b}[?2004h\u{1b}[?1003h\u{1b}[?1006hfull screen")
        try await shown("full screen")
        shell.loseConnection()

        try await eventually { connector.shells.count == 2 && model.phase == .connected }

        #expect(screen.contains("history"))
        #expect(!screen.contains("full screen"))
        #expect(view.inputState == TerminalInputState())
        #expect(!view.allowMouseReporting)
    }

    @Test func theClipboardIsOnlyWrittenByTheOwner() async throws {
        let shell = try await shell()
        let before = UIPasteboard.general.changeCount
        shell.print("\u{1b}]52;c;aGVsbG8=\u{07}\u{1b}]52;c;?\u{07}done")
        try await shown("done")
        #expect(model.clipboardRequest?.text == "hello")
        #expect(UIPasteboard.general.changeCount == before)
        #expect(shell.input.isEmpty)
    }

    @Test func aMarkedLinkOnlyGivesItsAddress() async throws {
        let shell = try await shell()
        shell.print("\u{1b}]8;;https://evil.example/\u{07}https://apple.com\u{1b}]8;;\u{07}\r\nend")
        try await shown("end")
        #expect(model.linkRequest == nil)
        #expect(view.link(at: center(column: 3, row: 0)) == "https://evil.example/")
        #expect(view.link(at: center(column: 1, row: 1)) == nil)
    }

    @Test func findsAWrittenAddressAcrossLines() async throws {
        let shell = try await shell()
        let address = "https://example.com/" + String(repeating: "a", count: view.getTerminal().cols)
        shell.print("see \(address) now")
        try await shown("now")
        #expect(view.link(at: center(column: 6, row: 0)) == address)
        #expect(view.link(at: center(column: 2, row: 1)) == address)
        #expect(view.link(at: center(column: 1, row: 0)) == nil)
    }

    @Test func survivesRandomOutputAndResizing() async throws {
        var random = SeededGenerator(seed: 7)
        var filter = TerminalOutputFilter()
        let pieces = [
            "\u{1b}[", "\u{1b}]", "\u{1b}P", "\u{1b}_", "\u{1b}", ";", "?", "0", "9", "69", "670", "99999",
            "h", "l",
            "s", "r", "m", "H", "J", "K", "L", "M", "P", "S", "T", "X", "@", "b", "t", "\u{07}", "\u{1b}\\",
            "\r\n",
            "日本", "👩‍💻", "e\u{301}", "text ", "\t", "\u{08}", "1049", "\u{1b}c", "\u{1b}M", "\u{1b}D", "8;;x",
            "52;c;",
        ]
        for round in 0..<300 {
            var output = Data()
            for _ in 0..<200 {
                output += Data((pieces.randomElement(using: &random) ?? "").utf8)
                if Int.random(in: 0..<20, using: &random) == 0 {
                    output.append(.random(in: 0...255, using: &random))
                }
            }
            view.show(filter.filter(output)[...])
            if round.isMultiple(of: 5) {
                view.frame.size = CGSize(
                    width: .random(in: 40...800, using: &random),
                    height: .random(in: 40...800, using: &random)
                )
                view.layoutIfNeeded()
            }
        }
        #expect(view.getTerminal().cols > 0)
    }

    @Test func aFloodLeavesTheMainActorResponsive() async throws {
        let shell = try await shell()
        shell.print(String(repeating: "0123456789 flood of output\r\n", count: 40_000) + "finished")
        var longest = Duration.zero
        let deadline = ContinuousClock.now + .seconds(60)
        while !screen.hasSuffix("finished\n"), ContinuousClock.now < deadline {
            let start = ContinuousClock.now
            try await Task.sleep(for: .milliseconds(1))
            longest = max(longest, ContinuousClock.now - start)
        }
        #expect(screen.contains("finished"))
        #expect(longest < .seconds(1))
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}
