import ServiceManagement

/// Whether the app opens when the owner logs in.
@MainActor
public protocol LoginItem {
    var isOn: Bool { get }
    func setOn(_ isOn: Bool)
}

public struct SystemLoginItem: LoginItem {
    public init() {}

    public var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// The switch reads ``isOn`` afterwards, so it goes back by itself if macOS refuses.
    public func setOn(_ isOn: Bool) {
        if isOn { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
    }
}
