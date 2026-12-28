import Foundation
import PluggedInCore

/// The part of `tailscale status --json` that says how to reach this Mac.
struct TailscaleStatus {
    private struct Document: Decodable {
        struct Node: Decodable {
            var name: String?
            var addresses: [String]?

            enum CodingKeys: String, CodingKey {
                case name = "DNSName"
                case addresses = "TailscaleIPs"
            }
        }
        struct Tailnet: Decodable {
            var hasNames: Bool?

            enum CodingKeys: String, CodingKey {
                case hasNames = "MagicDNSEnabled"
            }
        }
        var state: String
        var node: Node?
        var tailnet: Tailnet?

        enum CodingKeys: String, CodingKey {
            case state = "BackendState"
            case node = "Self"
            case tailnet = "CurrentTailnet"
        }
    }

    /// The name if the network has names, or else the IPv4 address. `nil` while Tailscale isn't connected.
    let address: HostAddress?

    init?(json: Data) {
        guard let document = try? JSONDecoder().decode(Document.self, from: json) else { return nil }
        guard document.state == "Running", let node = document.node else {
            address = nil
            return
        }
        let name = (node.name ?? "").trimmingCharacters(in: ["."])
        let hasNames = document.tailnet?.hasNames == true && !name.isEmpty
        address = (hasNames ? name : node.addresses?.first { !$0.contains(":") }).flatMap(HostAddress.init)
    }
}

enum NetworkWake {
    /// - Parameter settings: What `pmset -g` prints.
    static func isOn(settings: String) -> Bool {
        settings.split(separator: "\n").contains { $0.split(separator: " ").prefix(2) == ["womp", "1"] }
    }

    /// The network card behind the default route, or `nil` if that isn't one, such as a VPN.
    static func interface(route: String) -> String? {
        value(after: "interface:", in: route).flatMap { $0.hasPrefix("en") ? $0 : nil }
    }

    static func address(interface: String) -> MACAddress? {
        value(after: "ether", in: interface).flatMap(MACAddress.init)
    }

    private static func value(after name: String, in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let words = line.split(whereSeparator: \.isWhitespace)
            if words.count >= 2, words[0] == name { return String(words[1]) }
        }
        return nil
    }
}

extension HostKey {
    /// Reads a file such as `/etc/ssh/ssh_host_ed25519_key.pub`.
    init?(publicKeyFile text: String) {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count >= 2, let data = Data(base64Encoded: String(words[1])) else { return nil }
        self.init(wireFormat: data)
    }
}
