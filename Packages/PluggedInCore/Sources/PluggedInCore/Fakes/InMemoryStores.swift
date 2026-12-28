#if DEBUG
    import CryptoKit

    public actor InMemoryHostRepository: HostRepository {
        private var stored: [Host]

        public init(_ hosts: [Host] = []) {
            stored = hosts
        }

        public func hosts() -> [Host] { stored }

        public func save(_ host: Host) {
            if let index = stored.firstIndex(where: { $0.id == host.id }) {
                stored[index] = host
            } else {
                stored.append(host)
            }
        }

        public func delete(_ id: Host.ID) {
            stored.removeAll { $0.id == id }
        }
    }

    public actor InMemoryTrustStore: HostTrustStore {
        private var pins: [Host.ID: Set<HostKeyFingerprint>]

        /// - Parameter paired: Computers that are already paired, with the key ``FakeHostConnector`` presents.
        public init(paired: [Host] = []) {
            pins = Dictionary(
                uniqueKeysWithValues: paired.map { ($0.id, [FakeHostConnector.key(of: $0).fingerprint]) }
            )
        }

        public func verify(_ key: HostKey, for host: Host.ID) throws {
            guard let pinned = pins[host] else {
                throw HostTrustError.unknownHost(presented: key.fingerprint)
            }
            guard pinned.contains(key.fingerprint) else {
                throw HostTrustError.keyChanged(presented: key.fingerprint)
            }
        }

        public func pin(_ fingerprints: Set<HostKeyFingerprint>, for host: Host.ID) {
            pins[host] = fingerprints
        }

        public func isPaired(_ host: Host.ID) -> Bool { pins[host] != nil }
        public func removePins(for host: Host.ID) { pins[host] = nil }
    }

    public actor InMemoryCredentialStore: CredentialStore {
        private let key = P256.Signing.PrivateKey()
        private var credentials: [Host.ID: ScreenCredential] = [:]

        public init() {}

        public func signingKey() -> DeviceSigningKey { .software(key) }
        public func screenCredential(for host: Host.ID) -> ScreenCredential? { credentials[host] }

        public func setScreenCredential(_ credential: ScreenCredential, for host: Host.ID) {
            credentials[host] = credential
        }

        public func removeCredentials(for host: Host.ID) { credentials[host] = nil }
    }

    public struct FakeOwnerAuthenticator: OwnerAuthenticating {
        private let error: OwnerAuthenticationError?

        public init(error: OwnerAuthenticationError? = nil) {
            self.error = error
        }

        public func authenticate(reason: String) async throws {
            if let error { throw error }
        }

        public func lock() {}
    }

    /// Stands in for iCloud Keychain. Two models that share one behave like two devices.
    public actor InMemoryPairingExchange: PairingExchange {
        private var stored: [SharedComputer.ID: SharedComputer]
        private var waiting: [DevicePublicKey: PairingRequest] = [:]
        private var error: (any Error)?

        public init(_ computers: [SharedComputer] = []) {
            stored = Dictionary(uniqueKeysWithValues: computers.map { ($0.id, $0) })
        }

        /// Makes every call fail, as the Keychain does while the device is locked.
        public func fail(with error: (any Error)?) { self.error = error }

        public func computers() throws -> [SharedComputer] {
            try check()
            return stored.values.sorted { $0.code.host.name < $1.code.host.name }
        }

        public func share(_ computer: SharedComputer) throws {
            try check()
            stored[computer.id] = computer
        }

        public func stopSharing(_ id: SharedComputer.ID) throws {
            try check()
            stored[id] = nil
        }

        public func requests() throws -> [PairingRequest] {
            try check()
            return waiting.values.sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func send(_ request: PairingRequest) throws {
            try check()
            waiting[request.key] = request
        }

        public func withdrawRequest(of key: DevicePublicKey) throws {
            try check()
            waiting[key] = nil
        }

        /// Plays the Macs' part until the task is cancelled.
        public func allowEveryRequest() async {
            var seen: Set<PairingRequest.ID> = []
            repeat {
                // Answered only in the next round, so there is time to see the code.
                for request in waiting.values where !seen.insert(request.id).inserted {
                    stored[request.computer]?.answers[request.id] = .allowed
                }
            } while (try? await Task.sleep(for: .seconds(3))) != nil
        }

        private func check() throws {
            if let error { throw error }
        }
    }
#endif
