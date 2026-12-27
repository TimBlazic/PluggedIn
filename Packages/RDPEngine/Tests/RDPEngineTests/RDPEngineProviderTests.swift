import Foundation
import PluggedInCore
import RDPEngine
import Testing

struct RDPEngineProviderTests {
    @Test func leavesVNCToOtherEngines() {
        #expect(RDPEngineProvider().makeEngine(for: .vnc(port: .vnc)) == nil)
    }

    /// Xcode can keep using a package description from before FreeRDP was built, and then leaves RDP out
    /// without a word.
    @Test func offersRDPOnceFreeRDPIsBuilt() {
        let framework = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Artifacts/FreeRDP.xcframework")
        let isBuilt = FileManager.default.fileExists(atPath: framework.path)
        let engine = RDPEngineProvider().makeEngine(for: .rdp(port: .rdp))
        #expect((engine != nil) == isBuilt, "In Xcode, choose File > Packages > Reset Package Caches")
    }
}
