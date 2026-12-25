import Testing

@testable import PluggedInCore

struct RemotePathTests {
    @Test func parsesAbsolutePaths() throws {
        let path = try #require(RemotePath("/C:/Users//Ana/"))
        #expect(path.description == "/C:/Users/Ana")
        #expect(path.name == "Ana")
        #expect(path.parent?.description == "/C:/Users")
        #expect(RemotePath("/") == .root)
        #expect(RemotePath.root.parent == nil)
    }

    @Test(arguments: ["", "Users", "/a/../b", "/./a"])
    func rejectsPaths(_ text: String) {
        #expect(RemotePath(text) == nil)
    }

    @Test(arguments: ["", ".", "..", "../x", "a/b", "/", "a\0"])
    func rejectsNamesThatLeadElsewhere(_ name: String) {
        #expect(RemotePath.root.appending(name) == nil)
    }
}
