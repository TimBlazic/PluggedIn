import Foundation

/// The bytes of an entry in iCloud Keychain. The entry's account name is `id` for a computer and the key's
/// fingerprint for a request.
extension SharedComputer {
    private struct Entry: Codable {
        var version = 1
        var code: String
        var machine: String?
        var answers: [String: PairingAnswer]
    }

    /// The same computer always gives the same bytes, so an unchanged entry can be recognized.
    public func encoded() throws -> Data {
        let answers = answers.map { ($0.key.uuidString, $0.value) }
        return try JSONEncoder.sorted.encode(
            Entry(
                code: code.text,
                machine: machine?.rawValue,
                answers: Dictionary(uniqueKeysWithValues: answers)
            )
        )
    }

    /// Returns `nil` for an entry that is damaged or from a newer version.
    public init?(id: String, encoded data: Data) {
        guard let id = UUID(uuidString: id),
            let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.version == 1,
            let code = try? PairingCode(scanned: entry.code, id: id)
        else { return nil }
        self.init(code: code, machine: entry.machine.flatMap { MachineKind(rawValue: $0) })
        for (id, answer) in entry.answers {
            if let id = UUID(uuidString: id) { answers[id] = answer }
        }
    }
}

extension PairingRequest {
    private struct Entry: Codable {
        var version = 1
        var id: UUID
        var computer: UUID
        var deviceName: String
        var key: Data
    }

    public func encoded() throws -> Data {
        try JSONEncoder.sorted.encode(
            Entry(id: id, computer: computer, deviceName: deviceName, key: key.x963Representation)
        )
    }

    /// Returns `nil` for an entry that is damaged, from a newer version or under another key's name.
    public init?(fingerprint: String, encoded data: Data) {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.version == 1,
            let key = DevicePublicKey(x963Representation: entry.key), key.fingerprint == fingerprint
        else { return nil }
        self.init(id: entry.id, computer: entry.computer, deviceName: entry.deviceName, key: key)
    }
}

extension JSONEncoder {
    fileprivate static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}
