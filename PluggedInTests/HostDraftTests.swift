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
        var host = Host.samples[0]
        host.machine = .macBook
        host.chosenMachine = .nas
        var draft = HostDraft(host)
        draft.platform = .windows
        #expect(draft.host?.machine == nil)
        #expect(draft.host?.chosenMachine == .nas)
        #expect(draft.screenKind == .rdp)
        #expect(draft.screenPort == "3389")
    }

    @Test func wakingNeedsAValidAddress() {
        var draft = HostDraft(.samples[0])
        draft.macAddress = "3c:22:fb"
        #expect(draft.host == nil)
        draft.macAddress = "3c:22:fb:12:34:56"
        draft.wakeHelper = Host.samples[2].id
        #expect(draft.host?.wake?.helper == Host.samples[2].id)
        draft.macAddress = ""
        #expect(draft.host?.wake == nil)
    }
}
