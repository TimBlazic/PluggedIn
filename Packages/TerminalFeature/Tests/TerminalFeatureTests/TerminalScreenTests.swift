import PluggedInCore
import SwiftUI
import TerminalFeature
import Testing

@MainActor
struct TerminalScreenTests {
    @Test func renders() {
        let screen = TerminalScreen(host: Host.samples[0], connector: FakeHostConnector())
        #expect(ImageRenderer(content: screen).uiImage != nil)
    }
}
