#if FREERDP
    import Foundation
    import PluggedInCore
    import Testing

    @testable import RDPEngine

    @Suite(.timeLimit(.minutes(1)))
    struct FreeRDPEngineTests {
        private let credential = ScreenCredential(username: "tester", domain: nil, password: Secret("secret"))

        private func negotiation(type: UInt8, value: UInt8) -> [UInt8] {
            [3, 0, 0, 19, 14, 0xD0, 0, 0, 0x12, 0x34, 0, type, 0, 8, 0, value, 0, 0, 0]
        }

        private func end(of engine: FreeRDPEngine) async -> ScreenEvent? {
            var last: ScreenEvent?
            for await event in engine.events { last = event }
            return last
        }

        @Test(arguments: [("", "secret"), ("tester", ""), ("te\0ster", "secret")])
        func refusesUnusableCredentials(username: String, password: String) async throws {
            let server = try await LoopbackServer(answer: nil)
            let engine = FreeRDPEngine()
            await #expect(throws: ScreenError.authenticationFailed) {
                try await engine.start(
                    over: server,
                    credential: ScreenCredential(username: username, domain: nil, password: Secret(password))
                )
            }
            await server.close()
        }

        /// 0 is the old RDP encryption and 1 is TLS without CredSSP. Neither proves who the server is.
        @Test(arguments: [UInt8(0), 1])
        func refusesWeakerLogins(selectedProtocol: UInt8) async throws {
            let server = try await LoopbackServer(answer: negotiation(type: 2, value: selectedProtocol))
            let engine = FreeRDPEngine()
            await #expect(throws: ScreenError.unsupported) {
                try await engine.start(over: server, credential: credential)
            }
            await server.close()
        }

        @Test func reportsAServerThatIsNotRDP() async throws {
            let server = try await LoopbackServer(answer: Array("SSH-2.0-Test\r\n".utf8))
            let engine = FreeRDPEngine(connectTimeout: .seconds(1))
            await #expect(throws: ScreenError.self) {
                try await engine.start(over: server, credential: credential)
            }
            await server.close()
        }

        @Test func reportsAClosedPort() async throws {
            let server = try await LoopbackServer(answer: nil)
            await server.close()
            let engine = FreeRDPEngine()
            await #expect(throws: ScreenError.connectionLost) {
                try await engine.start(over: server, credential: credential)
            }
        }

        @Test func givesUpOnASilentServer() async throws {
            let server = try await LoopbackServer(answer: nil)
            let engine = FreeRDPEngine(connectTimeout: .milliseconds(300))
            await #expect(throws: ScreenError.connectionLost) {
                try await engine.start(over: server, credential: credential)
            }
            guard case .ended(.connectionLost)? = await end(of: engine) else {
                Issue.record("The engine has to say why it ended.")
                return
            }
            await server.close()
        }

        @Test func stopsWhileConnecting() async throws {
            let server = try await LoopbackServer(answer: nil)
            let engine = FreeRDPEngine()
            let start = Task { try await engine.start(over: server, credential: credential) }
            try await Task.sleep(for: .milliseconds(200))
            await engine.stop()
            await #expect(throws: ScreenError.self) { try await start.value }
            guard case .ended(nil)? = await end(of: engine) else {
                Issue.record("Stopping on purpose isn't an error.")
                return
            }
            await server.close()
        }

        @Test func endsWhenStoppedBeforeTheStart() async throws {
            let engine = FreeRDPEngine()
            await engine.stop()
            await engine.stop()
            guard case .ended(nil)? = await end(of: engine) else {
                Issue.record("The events have to finish.")
                return
            }
            let server = try await LoopbackServer(answer: nil)
            await #expect(throws: ScreenError.self) {
                try await engine.start(over: server, credential: credential)
            }
            await server.close()
        }
    }
#endif
