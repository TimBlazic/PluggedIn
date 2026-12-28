import Foundation
import PluggedInCore

/// What the app remembers on this Mac.
struct CompanionState: Codable, Equatable {
    /// Names this Mac and account to iPhones, whatever their name or address is.
    var computer = UUID()
    var isSharing = true
    var phones: [AllowedPhone] = []
    var declined: Set<PairingRequest.ID> = []
}

public struct AllowedPhone: Codable, Identifiable, Equatable, Sendable {
    public var name: String
    public var allowedAt: Date
    /// The line this app added to `authorized_keys`, or `nil` if the key was already there. Then something else
    /// added it, such as pairing with a QR code, and this app must not remove it.
    var addedLine: String?
    private var x963Representation: Data

    init(_ request: PairingRequest, allowedAt: Date, addedLine: String?) {
        name = request.deviceName
        self.allowedAt = allowedAt
        self.addedLine = addedLine
        x963Representation = request.key.x963Representation
    }

    public var id: Data { x963Representation }
    var key: DevicePublicKey? { DevicePublicKey(x963Representation: x963Representation) }
    /// Tells two phones with the same name apart.
    public var checkCode: String { key?.checkCode ?? "" }
    public var wasPairedBefore: Bool { addedLine == nil }
}

struct CompanionStateFile: Sendable {
    let url: URL

    /// Throws if the file is there but can't be read, because starting over would forget which keys to remove.
    func load() throws -> CompanionState {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            let state = CompanionState()
            try save(state)
            return state
        }
        return try JSONDecoder().decode(CompanionState.self, from: data)
    }

    func save(_ state: CompanionState) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
