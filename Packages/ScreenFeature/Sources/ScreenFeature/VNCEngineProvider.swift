import PluggedInCore

/// Doesn't offer an engine yet.
public struct VNCEngineProvider: ScreenEngineProviding {
    public init() {}

    public func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? { nil }
}
