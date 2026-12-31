import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import ScreenFeature

@Suite(.timeLimit(.minutes(1)))
struct VNCEngineTests {
    private let noPassword = ScreenCredential(password: Secret(""))
    private let blue: [UInt8] = [255, 0, 0, 0]
    private let red: [UInt8] = [0, 0, 255, 0]

    // MARK: Picture

    @Test func showsThePictureAndItsChanges() async throws {
        let (engine, server) = try await connect { [red, blue] peer in
            try await peer.welcome(width: 4, height: 2)
            try await peer.update(WireRect.raw(0, 0, 4, 2, pixel: red))
            try await peer.update(
                WireRect.raw(0, 0, 1, 1, pixel: blue),
                WireRect.header(1, 0, 3, 1, encoding: 1) + [0, 0, 0, 0]
            )
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .resized(let frame) = await events.next() else { throw Unexpected() }
        #expect(frame.size == ScreenSize(width: 4, height: 2))

        guard case .updated(let same, let changed) = await events.next() else { throw Unexpected() }
        #expect(same.surface === frame.surface)
        #expect(changed.map(\.size.width) == [1, 3])
        // The copied row overlaps its source: blue, red, red moves one to the right.
        #expect((0..<4).map { frame.pixel($0, 0) } == [.blue, .blue, .red, .red])
        #expect(frame.pixel(3, 1) == .red)
        await engine.stop()
        await server.close()
    }

    @Test func followsANewScreenSize() async throws {
        let (engine, server) = try await connect { [red, blue] peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.update(WireRect.raw(0, 0, 2, 2, pixel: red))
            try await peer.update(WireRect.header(0, 0, 3, 1, encoding: -223))
            _ = try await peer.read(10)
            #expect(
                try await peer.read(10)
                    == RFBMessage.updateRequest(for: .init(width: 3, height: 1), incremental: false)
            )
            try await peer.update(WireRect.raw(0, 0, 3, 1, pixel: blue))
            // A screen layout that comes with a failure status changes nothing.
            try await peer.update(
                WireRect.header(1, 1, 9, 9, encoding: -308) + [1, 0, 0, 0] + [UInt8](repeating: 0, count: 16),
                WireRect.raw(2, 0, 1, 1, pixel: red)
            )
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .resized = await events.next() else { throw Unexpected() }
        guard case .resized(let frame) = await events.next() else { throw Unexpected() }
        #expect(frame.size == ScreenSize(width: 3, height: 1))
        guard case .updated(let same, _) = await events.next() else { throw Unexpected() }
        #expect(same.surface === frame.surface)
        #expect(frame.pixel(2, 0) == .red)
        await engine.stop()
        await server.close()
    }

    /// Macs remember only that a request came, and forget it when they finish sending an update.
    @Test func keepsShowingAChangingScreenOverASlowConnection() async throws {
        let count = 20
        let (engine, server) = try await connect(VNCEngine(reminderInterval: .seconds(100))) { peer in
            try await peer.welcome(width: 64, height: 64)
            let request = PendingRequest()
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    while true {
                        _ = try await peer.read(10)
                        request.isPending.withLock { $0 = true }
                    }
                }
                for shade in 1...count {
                    while !request.isPending.withLock(\.self) { try await Task.sleep(for: .milliseconds(1)) }
                    let pixel = [UInt8](repeating: UInt8(shade), count: 4)
                    let update = [0, 0, 0, 1] + WireRect.raw(0, 0, 64, 64, pixel: pixel)
                    for start in stride(from: 0, to: update.count, by: 4096) {
                        try await Task.sleep(for: .milliseconds(3))
                        let end = min(start + 4096, update.count)
                        if end == update.count { request.isPending.withLock { $0 = false } }
                        try await peer.write(Array(update[start..<end]))
                    }
                }
                try await group.waitForAll()
            }
        }
        var events = engine.events.makeAsyncIterator()
        for _ in 1...count {
            switch await events.next() {
            case .resized, .updated: break
            default: throw Unexpected()
            }
        }
        await engine.stop()
        await server.close()
    }

    @Test func asksForThePublicEncodingWhenAppleTilesCannotBeRead() async throws {
        let (engine, server) = try await connect { [red] peer in
            try await peer.welcome(width: 2, height: 2, version: "003.889")
            let broken: [UInt8] = [0, 0, 0, 2, 9, 9]
            try await peer.update(WireRect.header(0, 0, 2, 2, encoding: 0x3F3) + broken)
            let encodings = RFBMessage.setEncodings(withAppleTiles: false)
            #expect(try await peer.read(encodings.count) == encodings)
            #expect(
                try await peer.read(10)
                    == RFBMessage.updateRequest(for: .init(width: 2, height: 2), incremental: false)
            )
            try await peer.update(WireRect.raw(0, 0, 2, 2, pixel: red))
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .resized = await events.next() else { throw Unexpected() }
        guard case .updated(let frame, _) = await events.next() else { throw Unexpected() }
        #expect(frame.pixel(1, 1) == .red)
        await engine.stop()
        await server.close()
    }

    @Test func asksAgainWhenARequestGotLost() async throws {
        let (engine, server) = try await connect(
            VNCEngine(reminderInterval: .milliseconds(50))
        ) { [red, blue] peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.update(WireRect.raw(0, 0, 2, 2, pixel: red))
            _ = try await peer.read(10)
            #expect(
                try await peer.read(10)
                    == RFBMessage.updateRequest(for: .init(width: 2, height: 2), incremental: true)
            )
            try await peer.update(WireRect.raw(0, 0, 2, 2, pixel: blue))
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .resized = await events.next() else { throw Unexpected() }
        guard case .updated = await events.next() else { throw Unexpected() }
        await engine.stop()
        await server.close()
    }

    // MARK: Hostile input

    @Test(
        arguments: [
            [9],  // A message that doesn't exist.
            [MacPasteboard.statusMessage, 0, 0, 0],  // Apple's messages from something that isn't a Mac.
            [0, 0, 0, 1] + WireRect.raw(1, 0, 2, 2, pixel: [1, 2, 3, 4]),
            [0, 0, 0, 1] + WireRect.header(65_535, 65_535, 65_535, 65_535, encoding: 0),
            [0, 0, 0, 1] + WireRect.header(0, 0, 65_535, 65_535, encoding: 16) + [255, 255, 255, 255],
            [0, 0, 0, 1] + WireRect.header(0, 0, 2, 2, encoding: 16) + [255, 255, 255, 255],
            [0, 0, 0, 1] + WireRect.header(0, 0, 2, 2, encoding: 1) + [0, 1, 0, 0],
            [0, 0, 0, 1] + WireRect.header(0, 0, 2, 2, encoding: 7),  // An encoding we didn't ask for.
            [3, 0, 0, 0, 255, 255, 255, 255],  // Four gigabytes of clipboard.
        ] as [[UInt8]]
    )
    func endsWhenTheComputerBreaksTheProtocol(_ message: [UInt8]) async throws {
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.write(message)
            try await peer.waitForClient()
        }
        #expect(await ending(of: engine) == .connectionLost)
        await server.close()
    }

    @Test(arguments: [(0, 100), (65_535, 65_535), (16_385, 1), (16_384, 16_384)])
    func refusesImpossibleScreenSizes(width: Int, height: Int) async throws {
        await #expect(throws: ScreenError.unsupported) {
            _ = try await connect { peer in
                try await peer.welcome(width: width, height: height)
            }
        }
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.update(WireRect.header(0, 0, width, height, encoding: -223))
            try await peer.waitForClient()
        }
        #expect(await ending(of: engine) == .unsupported)
        await server.close()
    }

    @Test func noticesAConnectionCutInTheMiddleOfAMessage() async throws {
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 100, height: 100)
            try await peer.write(
                [0, 0, 0, 1] + WireRect.raw(0, 0, 100, 100, pixel: [0, 0, 0, 0]).dropLast(7)
            )
        }
        #expect(await ending(of: engine) == .connectionLost)
        await server.close()
    }

    @Test(arguments: ["HTTP/1.1 400", "RFB 00x.008\n", "RFB 002.000\n"])
    func refusesOtherProtocols(_ banner: String) async throws {
        await #expect(throws: ScreenError.unsupported) {
            _ = try await connect { peer in
                try await peer.write(Array(banner.utf8))
                try await peer.waitForClient()
            }
        }
    }

    @Test func givesUpOnASilentComputer() async throws {
        let server = FakeRFBServer { try await $0.waitForClient() }
        let engine = VNCEngine(loginTimeout: .milliseconds(200))
        await #expect(throws: ScreenError.connectionLost) {
            try await engine.start(over: server, credential: noPassword)
        }
        #expect(await ending(of: engine) == .connectionLost)
        await server.close()
    }

    @Test func reportsAClosedTunnel() async throws {
        let server = FakeRFBServer { _ in }
        await server.close()
        await #expect(throws: ScreenError.connectionLost) {
            try await VNCEngine().start(over: server, credential: noPassword)
        }
    }

    // MARK: Login

    @Test func logsInWithAPassword() async throws {
        let challenge = [UInt8](0..<16)
        let expected = try VNCLogin.passwordResponse(challenge: challenge, password: Secret("secret"))
        let (engine, server) = try await connect(credential: ScreenCredential(password: Secret("secret"))) {
            peer in
            try await peer.write(Array("RFB 003.008\n".utf8))
            #expect(try await peer.read(12) == Array("RFB 003.008\n".utf8))
            try await peer.write([3, 16, 1, 2])
            #expect(try await peer.read(1) == [2])
            try await peer.write(challenge)
            let isCorrect = try await peer.read(16) == expected
            try await peer.write(RFBMessage.uint32(isCorrect ? 0 : 1))
            try await peer.describeScreen(width: 2, height: 2)
            try await peer.waitForClient()
        }
        await engine.stop()
        await server.close()
    }

    @Test func supportsTheOldestProtocolVersion() async throws {
        let (engine, server) = try await connect { peer in
            try await peer.write(Array("RFB 003.003\n".utf8))
            #expect(try await peer.read(12) == Array("RFB 003.003\n".utf8))
            try await peer.write(RFBMessage.uint32(1))
            try await peer.describeScreen(width: 2, height: 2)
            try await peer.waitForClient()
        }
        await engine.stop()
        await server.close()
    }

    @Test func reportsAWrongPassword() async throws {
        await #expect(throws: ScreenError.authenticationFailed) {
            _ = try await connect(credential: ScreenCredential(password: Secret("wrong"))) { peer in
                try await peer.write(Array("RFB 003.008\n".utf8))
                _ = try await peer.read(12)
                try await peer.write([1, 2])
                _ = try await peer.read(1)
                try await peer.write([UInt8](repeating: 7, count: 16))
                _ = try await peer.read(16)
                try await peer.write(RFBMessage.uint32(1))
                try await peer.waitForClient()
            }
        }
    }

    /// The classic login would let the computer guess the start of an account password.
    @Test func neverUsesAnAccountPasswordForTheClassicLogin() async throws {
        let account = ScreenCredential(username: "ana", password: Secret("account"))
        await #expect(throws: ScreenError.authenticationFailed) {
            _ = try await connect(credential: account) { peer in
                try await peer.write(Array("RFB 003.008\n".utf8))
                _ = try await peer.read(12)
                try await peer.write([1, 2])
                _ = try await peer.read(1)
                Issue.record("The engine chose the classic login")
            }
        }
    }

    @Test(arguments: [[1, 19], [1, 36], [2, 5, 18]] as [[UInt8]])
    func reportsLoginsItDoesNotKnow(_ offer: [UInt8]) async throws {
        await #expect(throws: ScreenError.unsupported) {
            _ = try await connect { peer in
                try await peer.write(Array("RFB 003.008\n".utf8))
                _ = try await peer.read(12)
                try await peer.write(offer)
                try await peer.waitForClient()
            }
        }
    }

    // MARK: Input

    @Test func sendsKeysPointerAndText() async throws {
        let received = Inbox()
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 100, height: 100)
            for _ in 0..<2 { await received.add(try await peer.read(6)) }
            for _ in 0..<2 { await received.add(try await peer.read(6)) }
            for _ in 0..<7 { await received.add(try await peer.read(8)) }
            try await peer.waitForClient()
        }
        await engine.send(.pointer(ScreenPoint(x: 300, y: 2), buttons: .secondary))
        await engine.send(.pointer(ScreenPoint(x: -5, y: 2), buttons: .primary))
        await engine.send(.scroll(at: ScreenPoint(x: 1, y: 2), horizontal: 0, vertical: 1))
        await engine.send(.key(.option, isDown: true))
        await engine.send(.text("Aš\n"))

        let messages = await received.wait(for: 11)
        #expect(messages[0] == [5, 4, 1, 44, 0, 2])
        #expect(messages[1] == [5, 1, 0, 0, 0, 2])
        // The held button stays down while the wheel turns.
        #expect(messages[2] == [5, 0b1_0001, 0, 1, 0, 2])
        #expect(messages[3] == [5, 1, 0, 1, 0, 2])
        #expect(messages[4] == [4, 1, 0, 0, 0, 0, 0xFF, 0xE9])
        #expect(messages[5] == [4, 1, 0, 0, 0, 0, 0, 0x41])
        #expect(messages[6] == [4, 0, 0, 0, 0, 0, 0, 0x41])
        #expect(messages[7] == [4, 1, 0, 0, 0x01, 0, 0x01, 0x61])
        #expect(messages[9] == [4, 1, 0, 0, 0, 0, 0xFF, 0x0D])
        await engine.stop()
        await server.close()
    }

    @Test func namesMacModifiersTheWayScreenSharingExpects() {
        #expect(VNCKeysym.keysym(for: .option, onMac: true) == 0xFFE7)
        #expect(VNCKeysym.keysym(for: .option, onMac: false) == 0xFFE9)
        #expect(VNCKeysym.keysym(for: .command, onMac: true) == 0xFFEB)
        #expect(VNCKeysym.keysym(for: .function(1), onMac: true) == 0xFFBE)
        #expect(VNCKeysym.keysym(for: .function(99), onMac: true) == nil)
    }

    // MARK: Clipboard

    @Test func exchangesTheClipboard() async throws {
        let received = Inbox()
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.write([3, 0, 0, 0, 0, 0, 0, 4, 0x63, 0x61, 0x66, 0xE9])
            await received.add(try await peer.read(12))
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .clipboard(let text, _) = await events.next() else { throw Unexpected() }
        #expect(text == "café")
        await engine.send(.clipboard("né€d"))
        let message = await received.wait(for: 1)[0]
        #expect(message.prefix(10) == [6, 0, 0, 0, 0, 0, 0, message[7], 0x6E, 0xE9])
        await engine.stop()
        await server.close()
    }

    @Test func exchangesTheClipboardWithAMac() async throws {
        let received = Inbox()
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 2, height: 2, version: "003.889")
            try await peer.write([0x14, 0, 0, 4, 0, 1, 0, 2])
            #expect(try await peer.read(8) == MacPasteboard.fetch(typesOnly: true))
            var types = try #require(MacPasteboard.content(""))
            types[2] = 1
            try await peer.write(types)
            #expect(try await peer.read(8) == MacPasteboard.fetch(typesOnly: false))
            try await peer.write(#require(MacPasteboard.content("čšž 👍")))
            let header = try await peer.read(16)
            await received.add(header + (try await peer.read(Int(header[15]))))
            try await peer.waitForClient()
        }
        var events = engine.events.makeAsyncIterator()
        guard case .clipboard(let text, _) = await events.next() else { throw Unexpected() }
        #expect(text == "čšž 👍")
        await engine.send(.clipboard("đ"))
        let message = await received.wait(for: 1)[0]
        #expect(
            try MacPasteboard.content(in: Array(message.dropFirst(16)), archiveSize: Int(message[11]))?.text
                == "đ"
        )
        await engine.stop()
        await server.close()
    }

    @Test func noticesAPasswordOnAMacClipboard() throws {
        func field(_ text: String) -> [UInt8] {
            RFBMessage.uint32(UInt32(text.utf8.count)) + Array(text.utf8)
        }
        let archive =
            RFBMessage.uint32(2)
            + field("public.utf8-plain-text") + RFBMessage.uint32(0) + RFBMessage.uint32(0) + field("secret")
            + field("org.nspasteboard.ConcealedType") + RFBMessage.uint32(0) + RFBMessage.uint32(0)
            + field("")
        let packed = try #require(ZlibDeflater.flushedStream(archive))
        #expect(
            try MacPasteboard.content(in: packed, archiveSize: archive.count)
                == MacPasteboard.Content(text: "secret", isPrivate: true)
        )
    }

    @Test func refusesHostileMacClipboards() throws {
        let hugeCount = try #require(ZlibDeflater.flushedStream([255, 255, 255, 255]))
        #expect(throws: RFBError.malformed) { try MacPasteboard.content(in: hugeCount, archiveSize: 4) }
        let hugeField = try #require(ZlibDeflater.flushedStream([0, 0, 0, 1, 255, 255, 255, 255]))
        #expect(throws: RFBError.malformed) { try MacPasteboard.content(in: hugeField, archiveSize: 8) }
        #expect(throws: RFBError.malformed) {
            try MacPasteboard.content(in: hugeField, archiveSize: 4_000_000)
        }
        #expect(try MacPasteboard.content(in: [], archiveSize: 0) == nil)
    }

    // MARK: Ending

    @Test func stoppingEndsTheEvents() async throws {
        let (engine, server) = try await connect { peer in
            try await peer.welcome(width: 2, height: 2)
            try await peer.waitForClient()
        }
        await engine.stop()
        await engine.stop()
        await engine.send(.text("late"))
        #expect(await ending(of: engine) == nil)
        await server.close()
    }

    @Test func stoppingDuringTheLoginEndsIt() async throws {
        let server = FakeRFBServer { try await $0.waitForClient() }
        let engine = VNCEngine()
        let login = Task { try await engine.start(over: server, credential: noPassword) }
        try await Task.sleep(for: .milliseconds(100))
        await engine.stop()
        await #expect(throws: ScreenError.connectionLost) { try await login.value }
        #expect(await ending(of: engine) == nil)
        await server.close()
    }

    // MARK: Helpers

    private struct Unexpected: Error {}

    private actor Inbox {
        private var messages: [[UInt8]] = []

        func add(_ message: [UInt8]) { messages.append(message) }

        func wait(for count: Int) async -> [[UInt8]] {
            while messages.count < count { try? await Task.sleep(for: .milliseconds(5)) }
            return messages
        }
    }

    private func connect(
        _ engine: VNCEngine = VNCEngine(loginTimeout: .seconds(10)),
        credential: ScreenCredential? = nil,
        script: @escaping FakeRFBServer.Script
    ) async throws -> (VNCEngine, FakeRFBServer) {
        let server = FakeRFBServer(script)
        try await engine.start(over: server, credential: credential ?? noPassword)
        return (engine, server)
    }

    /// Reads until the last event and returns its error.
    private func ending(of engine: VNCEngine) async -> ScreenError? {
        var error: ScreenError?
        for await event in engine.events {
            if case .ended(let reason) = event { error = reason }
        }
        return error
    }
}

private final class PendingRequest: Sendable {
    let isPending = Mutex(true)
}
