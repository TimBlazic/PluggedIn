import PluggedInCore

/// Doesn't offer an engine yet.
public struct RDPEngineProvider: ScreenEngineProviding {
    public init() {}

    public func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? { nil }
}
