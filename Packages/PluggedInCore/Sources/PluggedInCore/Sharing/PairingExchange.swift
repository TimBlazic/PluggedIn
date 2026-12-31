import Foundation

/// Carries pairing between the owner's devices. Every device writes only its own entry.
public protocol PairingExchange: Sendable {
    /// Entries that this version of the app can't read are left out. Throws if the entries can't be read at all,
    /// which doesn't mean that there are none.
    func computers() async throws -> [SharedComputer]
    /// Adds this Mac's entry or replaces it. Does nothing if it is the same already.
    func share(_ computer: SharedComputer) async throws
    func stopSharing(_ id: SharedComputer.ID) async throws

    func requests() async throws -> [PairingRequest]
    /// Adds this iPhone's request, or replaces its earlier one.
    func send(_ request: PairingRequest) async throws
    func withdrawRequest(of key: DevicePublicKey) async throws
}
