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

extension MachineKind {
    var name: String {
        switch self {
        case .macMini: "Mac mini"
        case .macBook: "MacBook"
        case .iMac: "iMac"
        case .laptop: "Laptop"
        case .desktop: "Desktop"
        case .server: "Server"
        }
    }
}
