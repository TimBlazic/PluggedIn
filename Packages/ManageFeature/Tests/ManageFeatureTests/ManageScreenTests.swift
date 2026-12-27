import ManageFeature
import PluggedInCore
import SwiftUI
import Testing

@MainActor
struct ManageScreenTests {
    @Test func renders() {
        let screen = ManageScreen(host: Host.samples[0], connector: FakeHostConnector())
        #expect(ImageRenderer(content: screen.frame(width: 400, height: 800)).uiImage != nil)
    }
}
