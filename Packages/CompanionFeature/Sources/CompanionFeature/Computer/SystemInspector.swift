import Foundation
import PluggedInCore
import SystemConfiguration

/// Reads this Mac's settings with the system's own tools, without changing any. It finds the same facts as
/// `setup/setup.sh`, but needs no administrator.
public struct SystemInspector: ComputerInspecting {
    private static let tailscalePaths = [
        "/usr/local/bin/tailscale",
        "/opt/homebrew/bin/tailscale",
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/run/current-system/sw/bin/tailscale",
        "/nix/var/nix/profiles/default/bin/tailscale",
    ]

    public init() {}

    public func report() async -> ComputerReport {
        async let tailscale = tailscale()
        async let machine = output("/usr/sbin/system_profiler", "SPHardwareDataType")
        async let mayLogIn = mayLogIn()
        async let isScreenSharingOn = isLoaded("com.apple.screensharing")
        async let wakeAddress = wakeAddress()
        let isRemoteLoginOn = await isLoaded("com.openssh.sshd")
        let username = NSUserName()
        return await ComputerReport(
            name: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ProcessInfo.processInfo.hostName,
            username: username,
            machine: machine.flatMap(MachineKind.init(macModel:)),
            tailscale: tailscale,
            isRemoteLoginOn: isRemoteLoginOn,
            mayLogIn: mayLogIn,
            isScreenSharingOn: isScreenSharingOn,
            isRemoteManagementOn: isRemoteManagementOn,
            fingerprints: isRemoteLoginOn ? fingerprints() : [],
            wakeAddress: wakeAddress
        )
    }

    private func tailscale() async -> ComputerReport.Tailscale {
        guard let path = Self.tailscalePaths.first(where: FileManager.default.isExecutableFile) else {
            return .missing
        }
        let status = await output(path, "status", "--json", "--peers=false")
        return status.flatMap { TailscaleStatus(json: Data($0.utf8)) }?.address.map { .connected($0) }
            ?? .disconnected
    }

    /// Asks launchd instead of connecting to the port, because a connection would start the service.
    private func isLoaded(_ service: String) async -> Bool {
        await output("/bin/launchctl", "print", "system/\(service)") != nil
    }

    private func mayLogIn() async -> Bool {
        let group = "com.apple.access_ssh"
        // Without the group, every account may log in.
        guard await output("/usr/sbin/dseditgroup", "-o", "read", group) != nil else { return true }
        return await output("/usr/sbin/dseditgroup", "-o", "checkmember", "-m", NSUserName(), group) != nil
    }

    private var isRemoteManagementOn: Bool {
        let path = "/Library/Application Support/Apple/Remote Desktop/RemoteManagement.launchd"
        return (try? String(contentsOfFile: path, encoding: .utf8))?.contains("enabled") ?? false
    }

    /// The app supports Ed25519 and ECDSA host keys, not RSA.
    private func fingerprints() async -> Set<HostKeyFingerprint> {
        let saved = savedFingerprints()
        guard saved.isEmpty else { return saved }
        // macOS creates the keys only when the first connection arrives.
        _ = await output("/usr/bin/ssh-keyscan", "-T", "5", "127.0.0.1")
        return savedFingerprints()
    }

    private func savedFingerprints() -> Set<HostKeyFingerprint> {
        Set(
            ["ed25519", "ecdsa"].compactMap { type in
                let path = "/etc/ssh/ssh_host_\(type)_key.pub"
                return (try? String(contentsOfFile: path, encoding: .utf8))
                    .flatMap(HostKey.init(publicKeyFile:))?.fingerprint
            }
        )
    }

    private func wakeAddress() async -> MACAddress? {
        guard let settings = await output("/usr/bin/pmset", "-g"), NetworkWake.isOn(settings: settings),
            let route = await output("/sbin/route", "-n", "get", "default"),
            let interface = NetworkWake.interface(route: route),
            let details = await output("/sbin/ifconfig", interface)
        else { return nil }
        return NetworkWake.address(interface: details)
    }

    /// Returns `nil` if the tool fails or takes too long.
    private func output(_ path: String, _ arguments: String...) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(filePath: path)
                process.arguments = arguments
                // Makes Tailscale's app act as its command line tool.
                process.environment = ProcessInfo.processInfo.environment.merging(["TAILSCALE_BE_CLI": "1"]) {
                    $1
                }
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return continuation.resume(returning: nil) }
                let deadline = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: deadline)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()
                continuation.resume(
                    returning: process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
                )
            }
        }
    }
}
