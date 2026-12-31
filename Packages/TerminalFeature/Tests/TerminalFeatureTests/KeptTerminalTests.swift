import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import TerminalFeature

@MainActor
struct KeptTerminalTests {
    private let connector = ScriptedConnector()
    private let mac = Host.samples.first { $0.platform == .macOS }!
    private let windows = Host.samples.first { $0.platform == .windows }!

    private func open(on host: Host, keepsRunning: Bool = true) async throws -> TerminalModel {
        let model = TerminalModel(host: host, connector: connector, keepsRunning: keepsRunning)
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        try await eventually { model.phase == .connected }
        return model
    }

    @Test func opensInsideTheProgramThatKeepsIt() async throws {
        connector.answer { _ in "screen\n" }
        let model = try await open(on: mac)
        #expect(model.kept == KeptTerminal(keeper: .screen))
        #expect(connector.shells.last?.command == KeptTerminal(keeper: .screen).attachCommand)
    }

    @Test(arguments: ["", "something else\n"])
    func opensAnOrdinaryShellWithoutOne(answer: String) async throws {
        connector.answer { _ in answer }
        let model = try await open(on: mac)
        #expect(model.kept == nil)
        #expect(connector.shells.last?.command == nil)
    }

    @Test func opensAnOrdinaryShellWhenCommandsAreRefused() async throws {
        let model = try await open(on: mac)
        #expect(model.kept == nil)
    }

    @Test func windowsIsNotAsked() async throws {
        connector.answer { _ in
            Issue.record("Windows can't keep a terminal")
            return ""
        }
        let model = try await open(on: windows)
        #expect(model.kept == nil)
    }

    @Test func switchingItOffOpensAnOrdinaryShell() async throws {
        connector.answer { _ in "screen\n" }
        let model = try await open(on: mac)
        model.keepsRunning = false
        try await eventually { model.phase == .connected && model.kept == nil }
        #expect(connector.shells.last?.command == nil)
    }

    @Test func leavingDoesNotEndIt() async throws {
        let scripts = Mutex<[String]>([])
        connector.answer { script in
            scripts.withLock { $0.append(script) }
            return "screen\n"
        }
        let model = try await open(on: mac)
        model.stop()
        try await settle()
        #expect(!scripts.withLock { $0 }.contains { $0.contains("quit") })

        await model.end()
        #expect(scripts.withLock { $0 }.contains { $0.contains("quit") })
    }
}
