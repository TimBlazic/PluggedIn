import PluggedInCore

extension HostPlatform {
    var name: String {
        switch self {
        case .macOS: "macOS"
        case .windows: "Windows"
        case .linux: "Linux"
        }
    }
}
