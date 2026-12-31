import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import TerminalFeature

@MainActor
struct TerminalModelTests {
    private let connector = ScriptedConnector()
    private let surface = FakeSurface()
    private let clock = TestClock()
    private let model: TerminalModel

    init() {
        model = TerminalModel(
            host: Host.samples[0],
            connector: connector,
            sleep: { [clock] in try await clock.sleep(for: $0) },
            now: { [clock] in clock.now }
        )
        model.surface = surface
    }

    private func start() async throws -> ScriptedShell {
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        try await eventually { model.phase == .connected }
        return try #require(connector.shells.last)
    }

    private func returnFromBackground() {
        model.appDidEnterBackground()
        model.appDidBecomeActive()
    }

    // MARK: Using a shell

    @Test func typesIntoTheEchoShell() async throws {
        let connector = FakeHostConnector()
        let model = TerminalModel(host: Host.samples[0], connector: connector)
        model.surface = surface
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        try await eventually { model.phase == .connected }

        model.send(Data("uptime".utf8))

        try await eventually { surface.shown.contains("uptime") }
    }

    @Test func waitsForTheRealSizeBeforeConnecting() async throws {
        #expect(connector.attempts == 0)
        let shell = try await start()
        #expect(shell.sizes == [TerminalSize(columns: 60, rows: 30)])
    }

    @Test func tellsTheShellAboutEachNewSizeOnce() async throws {
        let shell = try await start()
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        model.resize(to: TerminalSize(columns: 100, rows: 12))
        model.resize(to: TerminalSize(columns: 100, rows: 12))
        model.send(Data("x".utf8))

        try await eventually { shell.input == "x" }
        #expect(shell.sizes.map(\.columns) == [60, 100])
    }

    @Test func keepsInputInOrder() async throws {
        let shell = try await start()
        let expected = (0..<500).map { "\($0)," }.joined()
        for number in 0..<500 { model.send(Data("\(number),".utf8)) }
        try await eventually { shell.input.count == expected.count }
        #expect(shell.input == expected)
    }

    @Test func leavingClosesTheShellButNotTheSharedSession() async throws {
        let shell = try await start()
        model.stop()
        try await eventually { shell.isClosed }
        #expect(connector.sessions.allSatisfy { !$0.isClosed })
    }

    @Test func comingBackToTheScreenOpensOneNewShell() async throws {
        let first = try await start()
        model.stop()
        model.resume()
        model.resume()
        try await eventually { model.phase == .connected && connector.shells.count == 2 }
        try await eventually { first.isClosed }
        #expect(connector.shells.filter { !$0.isClosed }.count == 1)
    }

    @Test func closesAShellThatOpensAfterTheScreenIsGone() async throws {
        let connector = SlowConnector()
        let model = TerminalModel(host: Host.samples[0], connector: connector)
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        try await eventually { connector.session.isOpening }

        model.stop()
        connector.session.finishOpening()

        try await eventually { connector.session.shell.isClosed }
    }

    // MARK: Endings

    @Test func aShellThatExitsIsNotReconnected() async throws {
        try await start().exit()
        try await eventually { model.phase == .ended }
        returnFromBackground()
        try await settle()
        #expect(model.phase == .ended)
        #expect(connector.attempts == 1)
    }

    @Test func aFailedSendCountsAsALostConnection() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.failSending()
        model.send(Data("x".utf8))
        try await eventually { model.phase == .lost(.connectionLost) }
        #expect(shell.isClosed)
    }

    @Test func aLongLivedShellThatIsLostWaitsForTheOwner() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        #expect(connector.attempts == 1)

        model.reconnect()
        try await eventually { model.phase == .connected }
        #expect(connector.shells.count == 2)
    }

    @Test func reconnectingTwiceOpensOneShell() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }

        model.reconnect()
        model.reconnect()
        returnFromBackground()

        try await eventually { model.phase == .connected }
        try await settle()
        #expect(connector.shells.count == 2)
    }

    @Test func aNewShellStartsWithTheOldModesSwitchedOff() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.print("before")
        try await eventually { surface.shown == "before" }
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        model.reconnect()
        try await eventually { model.phase == .connected }
        #expect(surface.shown == "before" + TerminalReset.sequence)
    }

    // MARK: Returning to the app

    @Test func reconnectsWhenTheAppReturns() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        returnFromBackground()
        try await eventually { model.phase == .connected }
        #expect(connector.shells.count == 2)
    }

    @Test func reconnectsWhenTheLossIsNoticedJustAfterReturning() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(600))
        returnFromBackground()
        clock.advance(by: .seconds(5))
        shell.loseConnection()
        try await eventually { connector.shells.count == 2 && model.phase == .connected }
    }

    @Test func faceIDDoesNotCountAsReturning() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        model.appDidBecomeActive()
        try await settle()
        #expect(connector.attempts == 1)
    }

    @Test func givesUpAfterAFewAttempts() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        connector.fail(with: Array(repeating: HostConnectionError.unreachable, count: 20))

        returnFromBackground()

        try await eventually { model.phase == .lost(.unreachable) }
        try await settle()
        #expect(connector.attempts == 4)
        #expect(clock.sleeps == [.seconds(1), .seconds(3)])
    }

    @Test func triesAgainWhenTheSharedSessionTurnsOutToBeDead() async throws {
        connector.fail(with: [HostConnectionError.closed])
        _ = try await start()
        #expect(connector.attempts == 2)
    }

    // MARK: Trust

    @Test(arguments: [
        HostTrustError.unknownHost(presented: .sample), HostTrustError.keyChanged(presented: .sample),
    ])
    func anUnexpectedIdentityStopsForGood(error: HostTrustError) async throws {
        connector.fail(with: [error])
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        let problem = TerminalProblem(error)
        try await eventually { model.phase == .failed(problem) }
        returnFromBackground()
        try await settle()

        #expect(connector.attempts == 1)
        #expect(!problem.canTryAgain)
        #expect(problem.fingerprint == .sample)
    }

    @Test func anIdentityThatChangesWhileReconnectingIsNotJustALostConnection() async throws {
        let shell = try await start()
        clock.advance(by: .seconds(60))
        shell.loseConnection()
        try await eventually { model.phase == .lost(.connectionLost) }
        connector.fail(with: [HostTrustError.keyChanged(presented: .sample)])
        returnFromBackground()
        try await eventually { model.phase == .failed(.identityChanged(.sample)) }
        #expect(connector.shells.count == 1)
    }

    @Test(arguments: [OwnerAuthenticationError.cancelled, .failed, .unavailable])
    func refusedUnlockingIsNotRepeated(error: OwnerAuthenticationError) async throws {
        connector.fail(with: [error])
        model.resize(to: TerminalSize(columns: 60, rows: 30))
        try await eventually { model.phase == .failed(TerminalProblem(error)) }
        returnFromBackground()
        try await settle()
        #expect(connector.attempts == 1)
    }

    // MARK: Requests from the computer

    @Test func aWaitingClipboardRequestCannotBeSwapped() {
        model.computerWantsToCopy(Data("first".utf8))
        model.computerWantsToCopy(Data("second".utf8))
        #expect(model.takeClipboardRequest()?.text == "first")
        #expect(model.clipboardRequest == nil)
    }

    @Test func refusingTheClipboardStopsFurtherRequests() {
        model.computerWantsToCopy(Data("first".utf8))
        model.refuseClipboard()
        model.computerWantsToCopy(Data("second".utf8))
        #expect(model.clipboardRequest == nil)
    }

    @Test func ignoresClipboardContentThatIsNotReasonableText() {
        model.computerWantsToCopy(Data([0xff, 0xfe]))
        model.computerWantsToCopy(Data())
        model.computerWantsToCopy(Data(repeating: 0x61, count: ClipboardRequest.maximumBytes + 1))
        #expect(model.clipboardRequest == nil)
    }

    // MARK: Pasting

    @Test func pastesOneLineDirectly() {
        model.paste("ls")
        #expect(surface.sentText == "ls")
        #expect(model.pasteRequest == nil)
    }

    @Test func asksBeforePastingSeveralLines() throws {
        model.paste("rm a\nrm b")
        #expect(surface.sent.isEmpty)
        let request = try #require(model.pasteRequest)
        #expect(request.lineCount == 2)
        model.confirm(request)
        #expect(surface.sentText == "rm a\rrm b")
    }

    @Test func pastesSeveralLinesDirectlyWhenTheProgramMarksPastes() {
        surface.inputState.isBracketedPaste = true
        model.paste("a\nb")
        #expect(surface.sentText == "\u{1b}[200~a\rb\u{1b}[201~")
    }

    // MARK: Keys

    @Test func aModifierAppliesToOneKey() {
        model.tap(.control)
        model.press(.right)
        model.press(.right)
        #expect(surface.sentText == "\u{1b}[1;5C\u{1b}[C")
    }
}

/// A connection whose shell opens only when the test says so.
private final class SlowConnector: HostConnecting {
    let session = SlowSession()
    func connect(to host: Host) async throws -> any HostSession { session }
}

private final class SlowSession: HostSession {
    let shell = ScriptedShell(size: TerminalSize(columns: 1, rows: 1))
    private let waiting = Mutex<CheckedContinuation<Void, Never>?>(nil)

    var isOpening: Bool { waiting.withLock { $0 != nil } }

    func finishOpening() { waiting.withLock { $0.take() }?.resume() }

    func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel {
        await withCheckedContinuation { continuation in waiting.withLock { $0 = continuation } }
        return shell
    }
}
