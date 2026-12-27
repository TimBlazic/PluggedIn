import PluggedInCore

/// The few numbers worth showing next to a computer's name.
public struct HostVitals: Equatable, Sendable {
    /// Shares from 0 to 1.
    public var battery: Double?
    public var processor: Double?
    public var uptime: Duration?

    public init(battery: Double? = nil, processor: Double? = nil, uptime: Duration? = nil) {
        self.battery = battery
        self.processor = processor
        self.uptime = uptime
    }
}

/// Asks computers about themselves for screens outside this module.
public struct HostStatusReader: Sendable {
    private let connector: any HostConnecting

    public init(connector: any HostConnecting) {
        self.connector = connector
    }

    public func vitals(of host: Host) async throws -> HostVitals {
        let runner = HostRunner(host: host, connector: connector)
        let reading = try await runner.system.health(from: runner.run(runner.system.healthCommand))
        return HostVitals(
            battery: reading.battery?.level.value,
            processor: reading.cpu?.value,
            uptime: reading.uptime?.duration
        )
    }

    /// Finds out what kind of computer this is. Returns `nil` if it doesn't say.
    public func machineKind(of host: Host) async throws -> MachineKind? {
        let runner = HostRunner(host: host, connector: connector)
        return try await runner.system.machineKind(from: runner.run(runner.system.machineCommand))
    }

    /// Has `helper` send the signal that wakes `host`. It says nothing about whether the computer wakes.
    public func sendWakeSignal(to host: Host, from helper: Host) async throws {
        guard let address = host.wake?.macAddress else { return }
        let runner = HostRunner(host: helper, connector: connector)
        let result = try await runner.run(runner.system.wakeCommand(for: address))
        if result.has(.unsupported) {
            throw ManageError.failed("\(helper.name) needs Perl or Python to send the wake signal.")
        }
        guard result.has(.done) else {
            throw result.shortError.map(ManageError.failed) ?? ManageError.unexpectedOutput
        }
    }
}
