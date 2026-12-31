#if DEBUG
    import CryptoKit
    import Foundation
    import PluggedInCore

    /// A Mac that exists only in memory, for design work. It touches neither the Keychain nor `authorized_keys`.
    @MainActor
    public enum CompanionDemo {
        public enum Scene: String {
            case ready
            case request
            case unprepared
        }

        public static func model(_ scene: Scene) -> CompanionModel {
            let folder = URL.temporaryDirectory.appending(path: "companion-\(UUID())")
            let file = CompanionStateFile(url: folder.appending(path: "companion.json"))
            var state = CompanionState()
            let keys = AuthorizedKeys(folder: folder)
            if scene == .ready {
                let request = request(for: state.computer)
                let line = request.key.authorizedKeysLine(deviceName: request.deviceName)
                try? keys.add(line)
                state.phones = [AllowedPhone(request, allowedAt: .now, addedLine: line)]
            }
            try? file.save(state)
            let exchange = InMemoryPairingExchange()
            if scene == .request {
                let request = request(for: state.computer)
                Task { try? await exchange.send(request) }
            }
            return CompanionModel(
                inspector: DemoInspector(isPrepared: scene != .unprepared),
                exchange: exchange,
                owner: FakeOwnerAuthenticator(),
                keys: keys,
                file: file
            )
        }

        private static func request(for computer: UUID) -> PairingRequest {
            PairingRequest(
                computer: computer,
                deviceName: "iPhone",
                key: DevicePublicKey(P256.Signing.PrivateKey().publicKey)
            )
        }
    }

    public struct DemoLoginItem: LoginItem {
        public init() {}
        public var isOn: Bool { true }
        public func setOn(_ isOn: Bool) {}
    }

    private struct DemoInspector: ComputerInspecting {
        let isPrepared: Bool

        func report() async -> ComputerReport {
            ComputerReport(
                name: "Mac mini",
                username: "demo",
                machine: .macMini,
                tailscale: HostAddress("mac-mini.example.ts.net").map { .connected($0) } ?? .missing,
                isRemoteLoginOn: isPrepared,
                mayLogIn: true,
                isScreenSharingOn: isPrepared,
                isRemoteManagementOn: false,
                fingerprints: [HostKey(wireFormat: Data("demo".utf8)).fingerprint],
                wakeAddress: nil
            )
        }
    }
#endif
