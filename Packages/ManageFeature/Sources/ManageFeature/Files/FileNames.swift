import Foundation
import PluggedInCore

enum FileNames {
    private static let maximumBytes = 200

    /// A name that is safe for a file on the phone, made from one the computer chose.
    ///
    /// The result never contains a path, is never hidden and shows its real extension.
    static func local(from remoteName: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in remoteName.unicodeScalars {
            if "/\\:".unicodeScalars.contains(scalar) {
                scalars.append("_")
            } else if !DisplayText.isHidden(scalar) {
                scalars.append(scalar)
            }
        }
        let name = String(scalars)
            .trimmingCharacters(in: .whitespaces)
            .drop { $0 == "." || $0.isWhitespace }
        guard !name.isEmpty else { return "Download" }
        return shortened(String(name))
    }

    /// Cuts the middle, so the extension stays.
    private static func shortened(_ name: String) -> String {
        guard name.utf8.count > maximumBytes else { return name }
        let suffix = (name as NSString).pathExtension
        let ending = suffix.isEmpty || suffix.utf8.count > 20 ? "" : ".\(suffix)"
        var start = name.dropLast(ending.count)
        while start.utf8.count + ending.utf8.count > maximumBytes { start.removeLast() }
        return start + ending
    }

    /// Checks a name the owner typed. Windows gives some characters a meaning: `a\b` is a path and `a:b` is
    /// a hidden part of `a`.
    static func path(for name: String, in folder: RemotePath, on platform: HostPlatform) throws(ManageError)
        -> RemotePath
    {
        let forbidden = platform == .windows ? #"/\:*?"<>|"# : "/"
        guard !name.contains(where: { forbidden.contains($0) }),
            !name.unicodeScalars.contains(where: DisplayText.isHidden),
            let path = folder.appending(name)
        else { throw .failed("That name can't be used. Leave out these characters: \(forbidden)") }
        return path
    }
}
