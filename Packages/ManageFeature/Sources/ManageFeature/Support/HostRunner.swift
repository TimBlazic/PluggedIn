import PluggedInCore

/// Runs commands over the session the app shares between features. It never closes that session.
struct HostRunner: Sendable {
    let host: Host
    let connector: any HostConnecting

    var system: any SystemAdapter { host.platform.adapter }

    func run(_ command: RemoteCommand) async throws -> CommandResult {
        try await connector.connect(to: host).run(command)
    }
}
