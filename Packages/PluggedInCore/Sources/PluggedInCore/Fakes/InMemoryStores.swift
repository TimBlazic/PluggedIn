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
#endif
