import PluggedInCore
import Testing

@testable import ScreenFeature

struct EngineSelectionTests {
    @Test func skipsProvidersThatDoNotSupportTheMethod() {
        let providers: [any ScreenEngineProviding] = [NoEngine(), FakeScreenEngineProvider()]
        #expect(providers.makeEngine(for: .vnc(port: .vnc)) is FakeScreenEngine)
        #expect([any ScreenEngineProviding]().makeEngine(for: .vnc(port: .vnc)) == nil)
    }
}

private struct NoEngine: ScreenEngineProviding {
    func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? { nil }
}
