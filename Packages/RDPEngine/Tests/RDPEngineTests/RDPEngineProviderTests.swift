import PluggedInCore
import RDPEngine
import Testing

struct RDPEngineProviderTests {
    @Test func leavesVNCToOtherEngines() {
        #expect(RDPEngineProvider().makeEngine(for: .vnc(port: .vnc)) == nil)
    }
}
