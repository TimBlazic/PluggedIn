import Foundation

/// A link the owner tapped. The computer chose where it leads, so the owner sees the address first.
struct LinkRequest: Identifiable, Equatable {
    let id = UUID()
    /// The address as it would be opened, with international names in their unambiguous `xn--` form.
    let address: String
    /// `nil` when the app doesn't open this kind of address.
    let url: URL?
    let site: String?

    init?(_ text: String) {
        guard !text.isEmpty, text.utf8.count <= 4096,
            !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme),
            let site = URLComponents(url: url, resolvingAgainstBaseURL: false)?.encodedHost, !site.isEmpty
        {
            self.url = url
            self.site = site
            address = url.absoluteString
        } else {
            url = nil
            site = nil
            address = text.showingInvisibleCharacters
        }
    }
}

extension String {
    /// Characters that reorder or hide text could make it look like something else.
    var showingInvisibleCharacters: String {
        unicodeScalars.map { scalar in
            switch scalar.properties.generalCategory {
            case .format: "\\u{\(String(scalar.value, radix: 16))}"
            case .control where scalar != "\n" && scalar != "\t": "\\u{\(String(scalar.value, radix: 16))}"
            default: String(scalar)
            }
        }.joined()
    }
}

struct ClipboardRequest: Equatable {
    static let maximumBytes = 100_000

    let text: String

    init?(_ content: Data) {
        guard !content.isEmpty, content.count <= Self.maximumBytes,
            let text = String(data: content, encoding: .utf8)
        else { return nil }
        self.text = text
    }
}

/// Text with several lines, for a program that would run each line as soon as it arrives.
struct PasteRequest: Equatable {
    let text: String

    var lineCount: Int { text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count }
}
