/// What a computer looks like, for choosing its picture.
public enum MachineKind: String, Codable, CaseIterable, Sendable {
    case macMini = "mac-mini"
    case macStudio = "mac-studio"
    case macPro = "mac-pro"
    case macBook = "macbook"
    case iMac = "imac"
    case laptop
    case desktop
    case miniPC = "mini-pc"
    case raspberryPi = "raspberry-pi"
    case nas
    case server

    /// Recognizes a Mac by its model name, such as "MacBook Pro", anywhere in the text.
    public init?(macModel text: String) {
        let kinds: [(String, MachineKind)] = [
            ("MacBook", .macBook), ("iMac", .iMac), ("Mac mini", .macMini), ("Mac Studio", .macStudio),
            ("Mac Pro", .macPro),
        ]
        guard let kind = kinds.first(where: { text.contains($0.0) }) else { return nil }
        self = kind.1
    }
}

extension HostPlatform {
    /// Every kind, because a Mac can run Linux and a server can run Windows. The usual ones come first.
    public var machineKinds: [MachineKind] {
        let usual: [MachineKind] =
            switch self {
            case .macOS: [.macMini, .macBook, .iMac, .macStudio, .macPro]
            case .windows: [.desktop, .laptop, .miniPC, .server]
            case .linux: [.server, .desktop, .laptop, .miniPC, .raspberryPi, .nas]
            }
        return usual + MachineKind.allCases.filter { !usual.contains($0) }
    }
}

extension Host {
    /// The kind to show. It is a guess when setup didn't find out and the owner didn't choose.
    public var shownMachine: MachineKind {
        chosenMachine ?? machine ?? platform.machineKinds[0]
    }
}
