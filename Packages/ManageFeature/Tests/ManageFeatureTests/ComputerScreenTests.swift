import ManageFeature
import PluggedInCore
import SwiftUI
import Testing

@MainActor
struct ComputerScreenTests {
    @Test func renders() {
        let screen = ComputerScreen(host: Host.samples[0], connector: FakeHostConnector(), openTerminal: {})
        #expect(ImageRenderer(content: screen.frame(width: 400, height: 800)).uiImage != nil)
    }
}
