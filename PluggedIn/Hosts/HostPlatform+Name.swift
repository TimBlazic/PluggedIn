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
        case .macStudio: "Mac Studio"
        case .macPro: "Mac Pro"
        case .macBook: "MacBook"
        case .iMac: "iMac"
        case .laptop: "Laptop"
        case .desktop: "Desktop"
        case .miniPC: "Mini PC"
        case .raspberryPi: "Raspberry Pi"
        case .nas: "NAS"
        case .server: "Server"
        }
    }
}
