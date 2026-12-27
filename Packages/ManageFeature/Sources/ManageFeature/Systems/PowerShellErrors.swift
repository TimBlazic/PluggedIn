import Foundation

/// Windows PowerShell writes errors of an encoded command as XML. This takes the readable text out.
enum PowerShellErrors {
    static func plainText(_ text: String) -> String {
        guard text.hasPrefix("#< CLIXML") else { return text }
        let messages = text.matches(of: #/<S S="Error">(?<message>.*?)<\/S>/#.dotMatchesNewlines())
        return messages.map { decode($0.message) }.joined()
    }

    private static func decode(_ text: Substring) -> String {
        String(text).replacing(#/_x(?<code>[0-9A-Fa-f]{4})_/#) { match in
            UInt32(match.code, radix: 16).flatMap(Unicode.Scalar.init).map(String.init) ?? ""
        }
        .replacing("&lt;", with: "<")
        .replacing("&gt;", with: ">")
        .replacing("&quot;", with: "\"")
        .replacing("&apos;", with: "'")
        .replacing("&amp;", with: "&")
    }
}
