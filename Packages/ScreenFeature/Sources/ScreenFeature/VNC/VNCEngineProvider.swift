import PluggedInCore

public struct VNCEngineProvider: ScreenEngineProviding {
    public init() {}

    public func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? {
        switch method {
        case .vnc: VNCEngine()
        case .rdp: nil
        }
    }
}
