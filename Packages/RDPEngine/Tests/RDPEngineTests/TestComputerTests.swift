#if FREERDP
    import Foundation
    import Network
    import PluggedInCore
    import Testing

    @testable import RDPEngine

    /// Talks to a real RDP server, the test computer that `Scripts/test-computer.sh` starts on the Mac.
    @Suite(.enabled(if: TestComputer.port != nil), .serialized, .timeLimit(.minutes(1)))
    @MainActor
    struct TestComputerTests {
        @Test func signsInAndShowsTheScreen() async throws {
            let session = try await TestSession()
            try await session.waitForPixel(ScreenPoint(x: 1200, y: 20), toBe: 0xFF00_FF00)
            try await session.waitForPixel(ScreenPoint(x: 20, y: 700), toBe: 0xFF00_00FF)
            try await session.waitForPixel(ScreenPoint(x: 1200, y: 700), toBe: 0xFF80_8080)
            await session.stop()
        }

        @Test func reportsOnlyThePartThatMoves() async throws {
            let session = try await TestSession()
            let moving = ScreenRect(
                origin: ScreenPoint(x: 64, y: 256),
                size: ScreenSize(width: 384, height: 128)
            )
            try await session.wait {
                session.events.contains { event in
                    guard case .updated(_, let changed) = event, !changed.isEmpty else { return false }
                    return changed.allSatisfy { $0.intersection(moving) == $0 }
                }
            }
            await session.stop()
        }

        @Test(arguments: [("tester", "wrong"), ("nobody", TestComputer.password)])
        func refusesTheWrongLogin(username: String, password: String) async throws {
            let tunnel = try TestComputer.tunnel()
            let engine = FreeRDPEngine()
            await #expect(throws: ScreenError.authenticationFailed) {
                try await engine.start(
                    over: tunnel,
                    credential: ScreenCredential(username: username, domain: nil, password: Secret(password))
                )
            }
        }

        @Test func followsANewSize() async throws {
            let session = try await TestSession()
            await session.press(.function(1))
            try await session.wait { session.frame?.size == ScreenSize(width: 1024, height: 768) }
            try await session.waitForPixel(ScreenPoint(x: 1000, y: 20), toBe: 0xFF00_FF00)
            await session.press(.function(1))
            try await session.wait { session.frame?.size == TestSession.size }
            await session.stop()
        }

        @Test func drawsTheComputersPointer() async throws {
            let session = try await TestSession()
            await session.engine.send(.pointer(ScreenPoint(x: 900, y: 600), buttons: []))
            await session.press(.function(2))
            try await session.waitForPixel(ScreenPoint(x: 900, y: 600), toBe: 0xFFFF_00FF)
            await session.engine.send(.pointer(ScreenPoint(x: 1000, y: 600), buttons: []))
            try await session.waitForPixel(ScreenPoint(x: 1000, y: 600), toBe: 0xFFFF_00FF)
            try await session.waitForPixel(ScreenPoint(x: 900, y: 600), toBe: 0xFF80_8080)
            await session.stop()
        }

        @Test func receivesCopiedText() async throws {
            let session = try await TestSession()
            await session.press(.function(3))
            try await session.wait {
                session.clipboardTexts.contains("From the computer: čšž\nline two")
            }
            await session.stop()
        }

        @Test func sendsInput() async throws {
            let session = try await TestSession()
            let engine = session.engine
            _ = try await session.takeArrivedInput()
            await engine.send(.pointer(ScreenPoint(x: 300, y: 200), buttons: .primary))
            await engine.send(.pointer(ScreenPoint(x: 310, y: 210), buttons: []))
            await engine.send(.scroll(at: ScreenPoint(x: 310, y: 210), horizontal: 0, vertical: 1))
            await engine.send(.text("ž😀"))
            await session.press(.left)
            let arrived = try await session.takeArrivedInput()
            #expect(
                arrived == [
                    "pointer 0800 300 200", "pointer 9000 300 200", "pointer 0800 310 210",
                    "pointer 1000 310 210", "pointer 0388 310 210", "unicode 017e down", "unicode 017e up",
                    "unicode d83d down", "unicode d83d up", "unicode de00 down", "unicode de00 up",
                    "key e04b down", "key e04b up",
                ]
            )
            await session.stop()
        }

        @Test func sendsCopiedText() async throws {
            let session = try await TestSession()
            _ = try await session.takeArrivedInput()
            await session.engine.send(.clipboard("From the phone: čšž"))
            // The computer asks for the text after it hears that there is one.
            try await Task.sleep(for: .seconds(1))
            #expect(try await session.takeArrivedInput() == ["clipboard From the phone: čšž"])
            await session.stop()
        }

        @Test func letsGoOfHeldKeysAtTheEnd() async throws {
            let first = try await TestSession()
            _ = try await first.takeArrivedInput()
            await first.engine.send(.key(.control, isDown: true))
            await first.stop()

            let second = try await TestSession()
            #expect(try await second.takeArrivedInput() == ["key 1d down", "key 1d up"])
            await second.stop()
        }
    }

    enum TestComputer {
        static let password = "loopback-only"

        static var port: NetworkPort? {
            ProcessInfo.processInfo.environment["RDP_TEST_PORT"].flatMap(Int.init).flatMap(NetworkPort.init)
        }

        /// Connects without SSH, which the tests have no use for.
        final class Tunnel: PluggedInCore.Tunnel {
            private let connection: NWConnection

            init(to port: NetworkPort) {
                connection = NWConnection(
                    host: "127.0.0.1",
                    port: NWEndpoint.Port(integerLiteral: port.rawValue),
                    using: .tcp
                )
                connection.start(queue: .global())
            }

            func receive() async throws -> Data? {
                await withCheckedContinuation { continuation in
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                        continuation.resume(returning: data)
                    }
                }
            }

            func send(_ data: Data) async throws {
                await withCheckedContinuation { continuation in
                    connection.send(
                        content: data,
                        completion: .contentProcessed { _ in continuation.resume() }
                    )
                }
            }

            func close() async { connection.cancel() }
        }

        static func tunnel() throws -> Tunnel { Tunnel(to: try #require(port)) }
    }

    /// A signed in session that shows the test computer's screen.
    @MainActor
    private final class TestSession {
        static let size = ScreenSize(width: 1280, height: 720)

        let engine = FreeRDPEngine()
        private(set) var events: [ScreenEvent] = []
        private var reader: Task<Void, Never>?

        init() async throws {
            reader = Task { [weak self, events = engine.events] in
                for await event in events { self?.events.append(event) }
            }
            try await engine.start(
                over: TestComputer.tunnel(),
                credential: ScreenCredential(
                    username: "tester",
                    domain: nil,
                    password: Secret(TestComputer.password)
                )
            )
            // The engine asks for another size than the computer has, so this follows a change of size.
            try await wait { self.frame?.size == Self.size }
            try await waitForPixel(ScreenPoint(x: 20, y: 20), toBe: 0xFFFF_0000)
        }

        var frame: ScreenFrame? {
            events.lazy.reversed().compactMap { event in
                if case .resized(let frame) = event { frame } else { nil }
            }.first
        }

        var clipboardTexts: [String] {
            events.compactMap { if case .clipboard(let text, _) = $0 { text } else { nil } }
        }

        func press(_ key: ScreenKey) async {
            await engine.send(.key(key, isDown: true))
            await engine.send(.key(key, isDown: false))
        }

        /// Everything the computer has received since the last time.
        func takeArrivedInput() async throws -> [String] {
            let previous = clipboardTexts.count
            await press(.function(4))
            try await wait { self.clipboardTexts.count > previous }
            return clipboardTexts.last?.split(separator: "\n").dropFirst().map(String.init) ?? []
        }

        func wait(
            sourceLocation: SourceLocation = #_sourceLocation,
            until isTrue: () -> Bool
        ) async throws {
            for _ in 0..<100 {
                if isTrue() { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            Issue.record("Waited too long.", sourceLocation: sourceLocation)
        }

        func waitForPixel(
            _ point: ScreenPoint,
            toBe expected: UInt32,
            sourceLocation: SourceLocation = #_sourceLocation
        ) async throws {
            // Video compression changes colors a little.
            let isClose = { (actual: UInt32) in
                stride(from: UInt32(0), to: 32, by: 8).allSatisfy {
                    abs(Int(actual >> $0 & 0xFF) - Int(expected >> $0 & 0xFF)) <= 12
                }
            }
            for _ in 0..<100 {
                if let actual = pixel(at: point), isClose(actual) { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            let actual = pixel(at: point).map { String($0, radix: 16) } ?? "nothing"
            Issue.record(
                "Expected \(String(expected, radix: 16)) but found \(actual).",
                sourceLocation: sourceLocation
            )
        }

        private func pixel(at point: ScreenPoint) -> UInt32? {
            guard let frame, point.x < frame.size.width, point.y < frame.size.height else { return nil }
            let surface = frame.surface
            surface.lock(options: .readOnly, seed: nil)
            defer { surface.unlock(options: .readOnly, seed: nil) }
            let offset = point.y * surface.bytesPerRow + point.x * 4
            return surface.baseAddress.load(fromByteOffset: offset, as: UInt32.self)
        }

        /// Stops the session and checks that it ends without an error, and only once.
        func stop() async {
            await engine.stop()
            await reader?.value
            let ends = events.filter { if case .ended = $0 { true } else { false } }
            #expect(ends.count == 1)
            guard case .ended(nil)? = events.last else {
                Issue.record("Stopping on purpose isn't an error.")
                return
            }
        }
    }
#endif
