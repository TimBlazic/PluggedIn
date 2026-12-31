import Foundation

extension Bundle {
    /// The access group that the iPhone app and the Mac app have in common. Config/Info.plist fills it in, because
    /// it starts with the signing team.
    public var sharedKeychainGroup: String {
        object(forInfoDictionaryKey: "SharedKeychainGroup") as? String ?? ""
    }
}
