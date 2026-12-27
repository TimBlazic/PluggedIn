/// What a computer looks like, for choosing its picture.
public enum MachineKind: String, Codable, CaseIterable, Sendable {
    case macMini = "mac-mini"
    case macBook = "macbook"
    case iMac = "imac"
    case laptop
    case desktop
    case server
}

extension HostPlatform {
    /// The kinds an owner can choose from, most likely first.
    public var machineKinds: [MachineKind] {
        switch self {
        case .macOS: [.macMini, .macBook, .iMac]
        case .windows: [.desktop, .laptop]
        case .linux: [.server, .desktop, .laptop]
        }
    }
}

extension Host {
    /// The kind to show, which is a guess until setup or the owner told the app.
    public var shownMachine: MachineKind {
        machine.flatMap { platform.machineKinds.contains($0) ? $0 : nil } ?? platform.machineKinds[0]
    }
}
