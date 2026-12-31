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

    /// Reads a scanned code.
    ///
    /// - Parameter id: The resulting host's ``Host/id``. A QR code names none, so it gets a new one.
    public init(scanned text: String, id: Host.ID = Host.ID()) throws(PairingCodeError) {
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
                id: id,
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

    /// The code as text, which ``init(scanned:id:)`` reads.
    public var text: String {
        var fields = [
            ("v", String(Self.version)),
            ("name", host.name),
            ("addr", host.address.description),
            ("user", host.username),
            ("os", host.platform.rawValue),
        ]
        if host.port != .ssh { fields.append(("port", host.port.description)) }
        switch host.screen {
        case .vnc(let port): fields.append(("screen", "vnc:\(port)"))
        case .rdp(let port): fields.append(("screen", "rdp:\(port)"))
        case nil: break
        }
        if let wake = host.wake { fields.append(("mac", wake.macAddress.description)) }
        fields += fingerprints.map(\.description).sorted().map { ("fp", $0) }
        let query = fields.map { "\($0)=\(Self.percentEncoded($1))" }.joined(separator: "&")
        return "\(Self.scheme)://pair?\(query)"
    }

    private static func percentEncoded(_ text: String) -> String {
        text.utf8.map { byte in
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "-"), UInt8(ascii: "."),
                UInt8(ascii: "_"), UInt8(ascii: "~"):
                String(UnicodeScalar(byte))
            default: String(format: "%%%02X", byte)
            }
        }.joined()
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
