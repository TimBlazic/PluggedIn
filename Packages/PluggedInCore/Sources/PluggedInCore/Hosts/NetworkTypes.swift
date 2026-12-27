import Foundation

/// A host name, an IPv4 address or an IPv6 address without brackets.
///
/// Only characters that can appear in one of those are accepted, so an address is safe to show and log.
public struct HostAddress: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard (1...253).contains(text.utf8.count), !text.hasPrefix("-"), !text.hasPrefix(".") else {
            return nil
        }
        let isValid =
            text.contains(":")
            ? text.utf8.allSatisfy { $0.isHexDigit || $0 == UInt8(ascii: ":") || $0 == UInt8(ascii: ".") }
            : text.utf8.allSatisfy { $0.isLetterOrDigit || "-._".utf8.contains($0) }
        guard isValid else { return nil }
        rawValue = text
    }

    public var description: String { rawValue }
}

public struct NetworkPort: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt16

    /// Returns `nil` for 0 and for numbers above 65535.
    public init?(_ number: Int) {
        guard let value = UInt16(exactly: number), value > 0 else { return nil }
        rawValue = value
    }

    private init(known value: UInt16) {
        rawValue = value
    }

    public static let ssh = NetworkPort(known: 22)
    public static let vnc = NetworkPort(known: 5900)
    public static let rdp = NetworkPort(known: 3389)

    public var description: String { String(rawValue) }
}

public struct MACAddress: Hashable, Sendable, CustomStringConvertible {
    public let bytes: [UInt8]

    /// Accepts six hexadecimal pairs separated by colons or hyphens.
    public init?(_ text: String) {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "-" }
        let bytes = parts.compactMap { part in
            part.utf8.count == 2 && part.utf8.allSatisfy(\.isHexDigit) ? UInt8(part, radix: 16) : nil
        }
        guard parts.count == 6, bytes.count == 6 else { return nil }
        self.bytes = bytes
    }

    public var description: String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }
}

extension HostAddress: Codable {
    public init(from decoder: any Decoder) throws {
        self = try decoder.decodeValidated(String.self, HostAddress.init)
    }

    public func encode(to encoder: any Encoder) throws {
        try encoder.encodeSingle(rawValue)
    }
}

extension NetworkPort: Codable {
    public init(from decoder: any Decoder) throws {
        self = try decoder.decodeValidated(Int.self, NetworkPort.init)
    }

    public func encode(to encoder: any Encoder) throws {
        try encoder.encodeSingle(rawValue)
    }
}

extension MACAddress: Codable {
    public init(from decoder: any Decoder) throws {
        self = try decoder.decodeValidated(String.self, MACAddress.init)
    }

    public func encode(to encoder: any Encoder) throws {
        try encoder.encodeSingle(description)
    }
}

extension Decoder {
    fileprivate func decodeValidated<Raw: Decodable, Value>(
        _ type: Raw.Type,
        _ makeValue: (Raw) -> Value?
    ) throws -> Value {
        let container = try singleValueContainer()
        guard let value = makeValue(try container.decode(type)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid \(Value.self)")
        }
        return value
    }
}

extension Encoder {
    fileprivate func encodeSingle(_ value: some Encodable) throws {
        var container = singleValueContainer()
        try container.encode(value)
    }
}

extension UInt8 {
    fileprivate var isHexDigit: Bool {
        switch self {
        case UInt8(ascii: "0")...UInt8(ascii: "9"),
            UInt8(ascii: "a")...UInt8(ascii: "f"),
            UInt8(ascii: "A")...UInt8(ascii: "F"):
            true
        default: false
        }
    }

    fileprivate var isLetterOrDigit: Bool {
        switch self {
        case UInt8(ascii: "0")...UInt8(ascii: "9"),
            UInt8(ascii: "a")...UInt8(ascii: "z"),
            UInt8(ascii: "A")...UInt8(ascii: "Z"):
            true
        default: false
        }
    }
}
