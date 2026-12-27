import Foundation
import Testing

@testable import PluggedInCore

struct FakesTests {
    @Test func trustStoreRefusesUnknownAndChangedKeys() async throws {
        let store = InMemoryTrustStore()
        let host = UUID()
        let key = HostKey(wireFormat: Data("key".utf8))
        let other = HostKey(wireFormat: Data("other".utf8))

        await #expect(throws: HostTrustError.unknownHost(presented: key.fingerprint)) {
            try await store.verify(key, for: host)
        }
        await store.pin([key.fingerprint], for: host)
        try await store.verify(key, for: host)
        await #expect(throws: HostTrustError.keyChanged(presented: other.fingerprint)) {
            try await store.verify(other, for: host)
        }
    }

    @Test func fileSystemMovesFoldersWithTheirContents() async throws {
        let files = InMemoryFileSystem()
        let home = await files.homeDirectory()
        let folder = try #require(home.appending("old"))
        let moved = try #require(home.appending("new"))
        try await files.createFolder(at: folder)
        try await files.createFolder(at: try #require(folder.appending("inside")))
        try await files.move(folder, to: moved)
        #expect(try await files.contents(of: moved).map(\.path.name) == ["inside"])
        await #expect(throws: RemoteFileError.folderNotEmpty) {
            try await files.delete(RemoteFile(path: moved, kind: .folder))
        }
    }

    @Test func screenEngineDeliversAFrameAndEnds() async throws {
        let engine = FakeScreenEngine(size: ScreenSize(width: 4, height: 2))
        try await engine.start(
            over: FakeTunnel(localPort: .vnc),
            credential: ScreenCredential(password: Secret(""))
        )
        await engine.send(.text("hi"))
        await engine.stop()

        var sizes: [ScreenSize] = []
        for await event in engine.events {
            if case .resized(let frame) = event { sizes.append(frame.size) }
        }
        #expect(sizes == [ScreenSize(width: 4, height: 2)])
        #expect(engine.receivedInput == [.text("hi")])
    }
}
