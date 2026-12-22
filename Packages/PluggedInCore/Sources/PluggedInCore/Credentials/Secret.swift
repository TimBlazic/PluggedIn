import Foundation

/// Sensitive bytes, such as a password, that don't show up when a value is printed or logged.
///
/// It is deliberately not `Codable`, so a secret can't end up in a saved file by accident.
public struct Secret: Hashable, Sendable {
    private let bytes: Data

    public init(_ bytes: Data) {
        self.bytes = bytes
    }

    public init(_ text: String) {
        bytes = Data(text.utf8)
    }

    public var isEmpty: Bool { bytes.isEmpty }

    /// The only way to the content, named so that every use is easy to find in review.
    public func reveal() -> Data { bytes }

    public func revealText() -> String? { String(data: bytes, encoding: .utf8) }
}

extension Secret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "<secret>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
