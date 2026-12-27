import Foundation

/// The contents of the QR code a setup script shows. The format is described in `docs/pairing-code.md`.
public struct PairingCode: Hashable, Sendable {
    public static let scheme = "pluggedin"
    public static let version = 1

    public var host: Host
    public var fingerprints: Set<HostKeyFingerprint>

    public init(host: Host, fingerprints: Set<HostKeyFingerprint>) {
        self.host = host
        self.fingerprints = fingerprints
    }

    /// Reads a scanned code. The resulting host gets a new ``Host/id``.
    public init(scanned text: String) throws(PairingCodeError) {
        guard text.utf8.count <= 2048, let components = URLComponents(string: text),
            components.scheme == Self.scheme, components.host == "pair"
        else { throw .notAPairingCode }

        let fields = Dictionary(grouping: components.queryItems ?? [], by: \.name)
            .mapValues { $0.compactMap(\.value) }

        func required(_ name: String) throws(PairingCodeError) -> String {
            guard let value = try optional(name), !value.isEmpty else { throw .missing(name) }
            return value
        }
        func optional(_ name: String) throws(PairingCodeError) -> String? {
            let values = fields[name] ?? []
            guard values.count <= 1 else { throw .invalid(name) }
            return values.first
        }
        func parse<Value>(
            _ name: String,
            _ text: String,
            _ makeValue: (String) -> Value?
        ) throws(PairingCodeError) -> Value {
            guard let value = makeValue(text) else { throw .invalid(name) }
            return value
        }

        guard try required("v") == String(Self.version) else { throw .unsupportedVersion }

        let username = try parse("user", required("user"), Self.printable)
        let name = try parse("name", required("name"), Self.printable)
        let address = try parse("addr", required("addr"), HostAddress.init)
        let platform = try parse("os", required("os"), HostPlatform.init)

        var port = NetworkPort.ssh
        if let text = try optional("port") {
            port = try parse("port", text, Self.port)
        }
        var screen: ScreenMethod?
        if let text = try optional("screen") {
            screen = try parse("screen", text, Self.screenMethod)
        }
        var wake: WakeSettings?
        if let text = try optional("mac") {
            wake = WakeSettings(macAddress: try parse("mac", text, MACAddress.init))
        }

        var fingerprints: Set<HostKeyFingerprint> = []
        for text in fields["fp"] ?? [] {
            fingerprints.insert(try parse("fp", text, HostKeyFingerprint.init))
        }
        guard !fingerprints.isEmpty else { throw .missing("fp") }

        self.init(
            host: Host(
                name: name,
                address: address,
                port: port,
                username: username,
                platform: platform,
                screen: screen,
                wake: wake
            ),
            fingerprints: fingerprints
        )
    }

    private static func port(_ text: String) -> NetworkPort? {
        Int(text).flatMap(NetworkPort.init)
    }

    private static func screenMethod(_ text: String) -> ScreenMethod? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = port(String(parts[1])) else { return nil }
        switch parts[0] {
        case "vnc": return .vnc(port: port)
        case "rdp": return .rdp(port: port)
        default: return nil
        }
    }

    private static func printable(_ text: String) -> String? {
        let hidden = CharacterSet.controlCharacters.union(.newlines)
        return text.count <= 128 && text.unicodeScalars.allSatisfy { !hidden.contains($0) } ? text : nil
    }
}

public enum PairingCodeError: Error, Equatable, Sendable {
    case notAPairingCode
    case unsupportedVersion
    case missing(String)
    case invalid(String)
}
