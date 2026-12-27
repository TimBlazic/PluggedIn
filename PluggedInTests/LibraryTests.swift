import Foundation
import Testing

@testable import PluggedIn

struct LibraryTests {
    @Test(arguments: Library.all)
    func showsEveryText(of library: Library) {
        #expect(!library.texts.isEmpty)
        for text in library.texts {
            #expect(Bundle.main.url(forResource: text, withExtension: "txt") != nil, "\(text) is missing")
        }
        #expect(!library.fullText().isEmpty)
    }

    @Test func listsEveryPackageInTheApp() throws {
        struct Resolved: Decodable {
            struct Pin: Decodable { let identity: String }
            let pins: [Pin]
        }
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = project.appending(
            path: "PluggedIn.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        )
        let pins = try JSONDecoder().decode(Resolved.self, from: Data(contentsOf: file)).pins
        // Only a command line tool of SwiftTerm uses the argument parser.
        let packages = Set(pins.map(\.identity)).subtracting(["swift-argument-parser"])
        #expect(packages.isSubset(of: Library.all.map { $0.name.lowercased() }))
    }
}
