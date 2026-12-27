import Foundation
import ManageFeature
import PluggedInCore
import RDPEngine
import SSHTransport
import ScreenFeature
import SecureStore

/// The one place that chooses which implementation stands behind each interface in `PluggedInCore`.
struct AppDependencies {
    var hosts: any HostRepository
    var trust: any HostTrustStore
    var credentials: any CredentialStore
    var owner: any OwnerAuthenticating
    var pairing: any HostPairing
    var sessions: SessionPool
    var reachability: any HostReachabilityChecking
    var savedCommands: SavedCommandStore
    var screenEngines: [any ScreenEngineProviding]

    static func forLaunch() -> AppDependencies {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demo") { return .demo() }
        #endif
        return .live()
    }

    private static func live() -> AppDependencies {
        let trust = KeychainTrustStore()
        let owner = DeviceOwnerAuthenticator()
        let credentials = SecureEnclaveCredentialStore(owner: owner)
        let connector = SSHConnector(trust: trust, credentials: credentials)
        return AppDependencies(
            hosts: FileHostRepository(fileURL: .applicationSupportDirectory.appending(path: "hosts.json")),
            trust: trust,
            credentials: credentials,
            owner: owner,
            pairing: connector,
            sessions: SessionPool(connector: connector),
            reachability: TCPReachabilityChecker(),
            savedCommands: .shared,
            screenEngines: [VNCEngineProvider(), RDPEngineProvider()]
        )
    }

    #if DEBUG
        /// Sample computers that answer without a network, for design work and UI tests.
        static func demo(hosts: [Host] = Host.samples) -> AppDependencies {
            let connector = FakeHostConnector(handler: ManageDemo.respond)
            return AppDependencies(
                hosts: InMemoryHostRepository(hosts),
                trust: InMemoryTrustStore(),
                credentials: InMemoryCredentialStore(),
                owner: FakeOwnerAuthenticator(),
                pairing: connector,
                sessions: SessionPool(connector: connector),
                reachability: connector,
                savedCommands: SavedCommandStore(
                    fileURL: .temporaryDirectory.appending(path: "\(UUID()).json")
                ),
                screenEngines: [FakeScreenEngineProvider()]
            )
        }
    #endif
}
