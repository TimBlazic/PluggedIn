import PluggedInCore

extension Sequence where Element == any ScreenEngineProviding {
    /// Asks each provider in turn and returns the first engine offered.
    func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? {
        for provider in self {
            if let engine = provider.makeEngine(for: method) { return engine }
        }
        return nil
    }
}
