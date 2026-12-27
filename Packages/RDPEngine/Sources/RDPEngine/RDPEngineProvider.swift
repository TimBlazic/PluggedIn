import PluggedInCore

/// Offers RDP if this build contains FreeRDP, which `Scripts/build-freerdp.sh` builds.
public struct RDPEngineProvider: ScreenEngineProviding {
    public init() {}

    public func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? {
        #if FREERDP
            if case .rdp = method { return FreeRDPEngine() }
        #endif
        return nil
    }
}
