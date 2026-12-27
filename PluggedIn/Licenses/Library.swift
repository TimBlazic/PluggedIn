import Foundation

/// Someone else's work inside the app, whose license asks us to show its text.
nonisolated struct Library: Identifiable, Hashable {
    let name: String
    let license: String
    /// The text files in the app that belong to it.
    let texts: [String]

    var id: String { name }

    init(_ name: String, notice: String? = nil) {
        self.name = name
        license = "Apache 2.0"
        texts = [notice, "Apache-2.0"].compactMap(\.self)
    }

    private init(mit name: String, text: String) {
        self.name = name
        license = "MIT"
        texts = [text]
    }

    static let all = [
        Library("FreeRDP"),
        Library("OpenSSL"),
        Library(mit: "remotex", text: "remotex-MIT"),
        Library("swift-asn1", notice: "SwiftASN1-Notice"),
        Library("swift-atomics"),
        Library("swift-collections"),
        Library("swift-crypto", notice: "SwiftCrypto-Notice"),
        Library("swift-nio", notice: "SwiftNIO-Notice"),
        Library("swift-nio-ssh"),
        Library("swift-nio-transport-services"),
        Library("swift-system"),
        Library(mit: "SwiftTerm", text: "SwiftTerm-MIT"),
    ]

    func fullText() -> String {
        texts.compactMap { Bundle.main.url(forResource: $0, withExtension: "txt") }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n\n")
    }
}
