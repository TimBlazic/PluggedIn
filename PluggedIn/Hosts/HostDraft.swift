import Foundation
import PluggedInCore

/// A computer's details while the owner types them.
struct HostDraft: Equatable {
    enum ScreenKind: CaseIterable {
        case none
        case vnc
        case rdp
    }

    var name = ""
    var address = ""
    var port = NetworkPort.ssh.description
    var username = ""
    var platform = HostPlatform.macOS {
        didSet {
            guard platform != oldValue else { return }
            screenKind = Self.usualScreen(for: platform)
        }
    }
    var screenKind = Self.usualScreen(for: .macOS) {
        didSet {
            guard screenKind != oldValue else { return }
            screenPort = Self.usualPort(for: screenKind)
        }
    }
    var screenPort = NetworkPort.vnc.description

    private var original: Host?

    init() {}

    init(_ host: Host) {
        original = host
        name = host.name
        address = host.address.description
        port = host.port.description
        username = host.username
        platform = host.platform
        switch host.screen {
        case .vnc: screenKind = .vnc
        case .rdp: screenKind = .rdp
        case nil: screenKind = .none
        }
        screenPort = host.screen?.port.description ?? ""
    }

    /// The finished computer, or `nil` while something is missing or invalid.
    var host: Host? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !username.isEmpty, let address = HostAddress(address),
            let port = Self.port(port)
        else { return nil }

        var screen: ScreenMethod?
        if screenKind != .none {
            guard let port = Self.port(screenPort) else { return nil }
            screen = screenKind == .vnc ? .vnc(port: port) : .rdp(port: port)
        }
        return Host(
            id: original?.id ?? Host.ID(),
            name: name,
            address: address,
            port: port,
            username: username,
            platform: platform,
            screen: screen,
            wake: original?.wake
        )
    }

    private static func port(_ text: String) -> NetworkPort? {
        Int(text).flatMap(NetworkPort.init)
    }

    private static func usualScreen(for platform: HostPlatform) -> ScreenKind {
        switch platform {
        case .macOS: .vnc
        case .windows, .linux: .rdp
        }
    }

    private static func usualPort(for kind: ScreenKind) -> String {
        switch kind {
        case .none: ""
        case .vnc: NetworkPort.vnc.description
        case .rdp: NetworkPort.rdp.description
        }
    }
}
