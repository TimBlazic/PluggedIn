import PluggedInCore

/// Reaches computers over SSH, and pairs them with this device.
public struct SSHConnector: HostConnecting, HostPairing {
    private let trust: any HostTrustStore
    private let credentials: any CredentialStore
    private let deviceName: String
    let timing: SSHConnection.Timing

    /// - Parameter deviceName: Marks this device's line in a computer's `authorized_keys` file, so the owner
    ///   can find and remove it.
    public init(
        trust: any HostTrustStore,
        credentials: any CredentialStore,
        deviceName: String = "iPhone"
    ) {
        self.init(trust: trust, credentials: credentials, deviceName: deviceName, timing: .init())
    }

    init(
        trust: any HostTrustStore,
        credentials: any CredentialStore,
        deviceName: String = "iPhone",
        timing: SSHConnection.Timing
    ) {
        self.trust = trust
        self.credentials = credentials
        self.deviceName = deviceName
        self.timing = timing
    }

    public func connect(to host: Host) async throws -> any HostSession {
        try await logInWithKey(to: host) { [trust] key in try await trust.verify(key, for: host.id) }
    }

    public func hostKey(of host: Host) async throws -> HostKey {
        struct Presented: Error {
            let key: HostKey
        }
        do {
            // Refusing the key ends the connection before it reaches the login.
            let connection = try await SSHConnection.open(
                to: host,
                login: .key { throw HostConnectionError.closed },
                timing: timing,
                checkHostKey: { throw Presented(key: $0) }
            )
            await connection.close()
            throw HostConnectionError.closed
        } catch let presented as Presented {
            return presented.key
        }
    }

    public func pair(
        _ host: Host,
        expecting fingerprints: Set<HostKeyFingerprint>,
        password: Secret
    ) async throws {
        let publicKey = try await credentials.signingKey().publicKey
        let installer = KeyInstaller(publicKey: publicKey, deviceName: deviceName)

        let passwordSession = SSHHostSession(
            connection: try await SSHConnection.open(
                to: host,
                login: .password(password),
                timing: timing,
                checkHostKey: Self.check(for: fingerprints)
            ),
            platform: host.platform
        )
        do {
            try await installer.install(over: passwordSession)
        } catch {
            await passwordSession.close()
            throw error
        }
        await passwordSession.close()
        try await pair(host, expecting: fingerprints)
    }

    public func pair(_ host: Host, expecting fingerprints: Set<HostKeyFingerprint>) async throws {
        try await logInWithKey(to: host, checkHostKey: Self.check(for: fingerprints)).close()
        try await trust.pin(fingerprints, for: host.id)
    }

    private static func check(for fingerprints: Set<HostKeyFingerprint>) -> HostKeyCheck {
        { key in
            guard fingerprints.contains(key.fingerprint) else {
                throw HostTrustError.unknownHost(presented: key.fingerprint)
            }
        }
    }

    private func logInWithKey(
        to host: Host,
        checkHostKey: @escaping HostKeyCheck
    ) async throws -> SSHHostSession {
        let connection = try await SSHConnection.open(
            to: host,
            login: .key { [credentials] in try await credentials.signingKey() },
            timing: timing,
            checkHostKey: checkHostKey
        )
        return SSHHostSession(connection: connection, platform: host.platform)
    }
}
