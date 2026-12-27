#if DEBUG
    import Foundation

    extension Host {
        /// One computer of each kind, at addresses reserved for documentation.
        public static let samples: [Host] = [
            sample("Mac mini", "192.0.2.10", .macOS, .vnc(port: .vnc)),
            sample("Office PC", "192.0.2.20", .windows, .rdp(port: .rdp)),
            sample("Home server", "192.0.2.30", .linux, nil),
        ]

        private static func sample(
            _ name: String,
            _ address: String,
            _ platform: HostPlatform,
            _ screen: ScreenMethod?
        ) -> Host {
            guard let address = HostAddress(address) else { preconditionFailure("Invalid sample address") }
            return Host(name: name, address: address, username: "demo", platform: platform, screen: screen)
        }
    }
#endif
