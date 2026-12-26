import Foundation
import NIOSSH
import PluggedInCore

extension NIOSSHPrivateKey {
    init(_ key: DeviceSigningKey) {
        switch key {
        case .secureEnclave(let key): self.init(secureEnclaveP256Key: key)
        #if DEBUG
            case .software(let key): self.init(p256Key: key)
        #endif
        }
    }
}

extension HostKey {
    /// Returns `nil` only if the library changes how it writes a key.
    init?(_ key: NIOSSHPublicKey) {
        let fields = String(openSSHPublicKey: key).split(separator: " ")
        guard fields.count >= 2, let wireFormat = Data(base64Encoded: String(fields[1])) else { return nil }
        self.init(wireFormat: wireFormat)
    }
}
