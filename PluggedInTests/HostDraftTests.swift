import PluggedInCore
import Testing

@testable import PluggedIn

struct HostDraftTests {
    @Test func editingWithoutChangesKeepsEverything() throws {
        for sample in Host.samples {
            var host = sample
            host.wake = WakeSettings(macAddress: try #require(MACAddress("aa:bb:cc:00:11:22")))
            #expect(HostDraft(host).host == host)
        }
    }

    @Test func needsEveryDetail() {
        var draft = HostDraft()
        #expect(draft.host == nil)
        draft.name = "Mac"
        draft.address = "mac-mini"
        draft.username = "ana"
        #expect(draft.host?.screen == .vnc(port: .vnc))
        draft.port = "70000"
        #expect(draft.host == nil)
    }

    @Test func choosingWindowsSuggestsRDP() {
        var draft = HostDraft()
        draft.platform = .windows
        #expect(draft.screenKind == .rdp)
        #expect(draft.screenPort == "3389")
    }
}
