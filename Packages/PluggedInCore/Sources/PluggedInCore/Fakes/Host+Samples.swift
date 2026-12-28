#if DEBUG
    import Foundation

    extension Host {
        /// Computers of each kind, at addresses reserved for documentation. The last one is ``asleep``.
        public static let samples: [Host] = [
            macMini,
            sample("Office PC", 20, .windows, .desktop, .rdp(port: .rdp)),
            sample("Home server", 30, .linux, .server, nil),
            sample("MacBook Pro", 40, .macOS, .macBook, .vnc(port: .vnc)),
            asleep,
        ]

        private static let macMini = sample("Mac mini", 10, .macOS, .macMini, .vnc(port: .vnc))

        /// The Mac mini can wake it.
        public static let asleep: Host = {
            var host = sample("Studio iMac", 50, .macOS, .iMac, .vnc(port: .vnc))
            host.wake = MACAddress("02:00:5e:10:00:01").map {
                WakeSettings(macAddress: $0, helper: macMini.id)
            }
            return host
        }()

        fileprivate static let macBookAir = sample("MacBook Air", 60, .macOS, .macBook, .vnc(port: .vnc))

        private static func sample(
            _ name: String,
            _ number: Int,
            _ platform: HostPlatform,
            _ machine: MachineKind,
            _ screen: ScreenMethod?
        ) -> Host {
            guard let address = HostAddress("192.0.2.\(number)") else {
                preconditionFailure("Invalid sample address")
            }
            return Host(
                name: name,
                address: address,
                username: "demo",
                platform: platform,
                machine: machine,
                screen: screen
            )
        }
    }

    extension SharedComputer {
        /// A Mac that isn't in the list yet.
        public static let sample = SharedComputer(
            code: PairingCode(
                host: .macBookAir,
                fingerprints: [FakeHostConnector.key(of: .macBookAir).fingerprint]
            ),
            machine: .macBook
        )
    }
#endif
