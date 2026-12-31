import Foundation

/// An iPhone asking a Mac to accept its key.
public struct PairingRequest: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let computer: SharedComputer.ID
    /// Up to 64 characters without line breaks. iOS gives apps only "iPhone" here, so it doesn't tell two apart.
    public let deviceName: String
    public let key: DevicePublicKey

    public init(
        id: UUID = UUID(),
        computer: SharedComputer.ID,
        deviceName: String,
        key: DevicePublicKey
    ) {
        self.id = id
        self.computer = computer
        self.deviceName = String(
            deviceName.filter { !$0.unicodeScalars.contains(where: Self.hidden.contains) }.prefix(64)
        )
        self.key = key
    }

    private static let hidden = CharacterSet.controlCharacters.union(.newlines)
}
