import PluggedInCore
import SwiftUI
import TerminalFeature
import Testing

@MainActor
struct TerminalScreenTests {
    @Test func renders() {
        let connector = FakeHostConnector()
        let screen = TerminalScreen(
            host: Host.samples[0],
            connector: connector,
            watcher: WorkWatcher(connector: connector)
        )
        #expect(ImageRenderer(content: screen).uiImage != nil)
    }
}
