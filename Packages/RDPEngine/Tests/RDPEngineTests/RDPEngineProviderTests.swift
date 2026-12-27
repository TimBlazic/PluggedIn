import PluggedInCore
import RDPEngine
import Testing

struct RDPEngineProviderTests {
    @Test func leavesVNCToOtherEngines() {
        #expect(RDPEngineProvider().makeEngine(for: .vnc(port: .vnc)) == nil)
    }

    @Test func offersRDPOnlyWithFreeRDP() {
        let engine = RDPEngineProvider().makeEngine(for: .rdp(port: .rdp))
        #if FREERDP
            #expect(engine != nil)
        #else
            #expect(engine == nil)
        #endif
    }
}
