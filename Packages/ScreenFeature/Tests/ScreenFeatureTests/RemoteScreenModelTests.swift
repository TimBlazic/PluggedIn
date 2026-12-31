import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import ScreenFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteScreenModelTests {
    private let host = Host.samples[0]
    private let connector = FakeHostConnector()
    private let credentials = InMemoryCredentialStore()
    private let engines = ScriptedEngines()
    private let pasteboard = MemoryPasteboard()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    // MARK: Connecting

    @Test func asksForALoginAndSavesItWhenAsked() async throws {
        let model = model()
        model.connect()
        try await wait { model.isAskingForLogin(wasRejected: false) }
        #expect(engines.made.first?.credential == nil)

        model.connect(with: draft(saved: true))
        try await wait { model.controls != nil }
        #expect(engines.made.last?.credential?.username == "ana")
        let saved = await credentials.screenCredential(for: host.id)
        #expect(saved?.password == Secret("secret"))
    }

    @Test func doesNotSaveUnlessAsked() async throws {
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        #expect(await credentials.screenCredential(for: host.id) == nil)
    }

    @Test func asksAgainAfterARejectedLoginAndSavesNothing() async throws {
        engines.startError = .authenticationFailed
        let model = model()
        model.connect(with: draft(saved: true))
        try await wait { model.isAskingForLogin(wasRejected: true) }
        #expect(await credentials.screenCredential(for: host.id) == nil)
        #expect(model.draft.username == "ana")
        #expect(model.draft.password.isEmpty)
    }

    @Test func usesTheSavedLogin() async throws {
        await credentials.setScreenCredential(ScreenCredential(password: Secret("saved")), for: host.id)
        let model = model()
        model.connect()
        try await wait { model.controls != nil }
        #expect(engines.made.last?.credential?.password == Secret("saved"))
    }

    /// The computer has to prove its identity before anyone types a password for it.
    @Test func stopsAtAnUnknownIdentityWithoutAWayAround() async throws {
        let fingerprint = HostKey(wireFormat: Data("other".utf8)).fingerprint
        for error in [
            HostTrustError.keyChanged(presented: fingerprint), .unknownHost(presented: fingerprint),
        ] {
            let model = model(connector: FailingConnector(error: error))
            model.connect()
            try await wait { model.failure != nil }
            #expect(model.failure?.canReconnect == false)
            #expect(model.failure?.presentedFingerprint == fingerprint)
            #expect(engines.made.isEmpty)
        }
    }

    @Test(arguments: [
        (HostConnectionError.unreachable, ScreenFailure.unreachable),
        (.authenticationFailed, .loginRefused),
        (.channelRefused, .tunnelRefused),
        (.closed, .connectionLost),
    ])
    func explainsConnectionProblems(error: HostConnectionError, failure: ScreenFailure) async throws {
        let model = model(connector: FailingConnector(error: error))
        model.connect()
        try await wait { model.failure == failure }
        #expect(failure.canReconnect)
    }

    @Test func reportsAMethodWithoutAnEngine() async throws {
        let model = RemoteScreenModel(
            host: host,
            connector: connector,
            credentials: credentials,
            engines: [],
            unlocker: unlocker(connector: connector),
            pasteboard: pasteboard
        )
        model.connect()
        try await wait { model.failure == .unsupported }
    }

    // MARK: Ending

    @Test func reconnectsAfterALostConnection() async throws {
        let model = model()
        model.connect(with: draft(saved: true))
        try await wait { model.controls != nil }
        engines.made.last?.emit(.ended(.connectionLost))
        try await wait { model.failure == .connectionLost }

        model.connect()
        try await wait { model.controls != nil }
        #expect(engines.made.count == 2)
    }

    @Test func reconnectsByItselfAfterReturningToTheApp() async throws {
        let model = model()
        model.connect(with: draft(saved: true))
        try await wait { model.controls != nil }
        model.wentToBackground()
        model.returnedToForeground()
        engines.made.last?.emit(.ended(.connectionLost))
        try await wait { engines.made.count == 2 && model.controls != nil }
        // Only once, so a computer that keeps hanging up doesn't cause a loop.
        engines.made.last?.emit(.ended(.connectionLost))
        try await wait { model.failure == .connectionLost }
    }

    @Test func leavingStopsTheEngineAndKeepsTheSharedSession() async throws {
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        model.disconnect()
        try await wait { engines.made.last?.isStopped == true }
        #expect(connector.openedSessions.allSatisfy { !$0.isClosed })
    }

    @Test func leavingDuringTheLoginStopsTheEngine() async throws {
        engines.hangsOnStart = true
        let model = model()
        model.connect(with: draft(saved: true))
        try await wait { engines.made.last?.credential != nil }
        model.disconnect()
        try await wait { engines.made.last?.isStopped == true }
        #expect(await credentials.screenCredential(for: host.id) == nil)
    }

    // MARK: Input and clipboard

    @Test func sendsInputInOrder() async throws {
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        let letters = "abcdefgh".map(String.init)
        for letter in letters { model.controls?.keyboard.type(letter) }
        try await wait { engines.made.last?.inputs.count == letters.count }
        #expect(engines.made.last?.inputs == letters.map { .text($0) })
    }

    @Test func clipboardsMoveOnlyWhenAsked() async throws {
        pasteboard.text = "phone"
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        engines.made.last?.emit(.clipboard("computer"))
        try await wait { model.computerClipboard == "computer" }
        #expect(pasteboard.text == "phone")
        #expect(pasteboard.reads == 0)
        #expect(engines.made.last?.inputs.isEmpty == true)

        model.sendPhoneClipboard()
        try await wait { engines.made.last?.inputs == [.clipboard("phone")] }
        model.copyComputerClipboard()
        #expect(pasteboard.text == "computer")
    }

    @Test func sharesTheClipboardOnceTurnedOn() async throws {
        pasteboard.text = "old"
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        model.sharing.isOn = true
        #expect(!model.sharePhoneClipboard())

        pasteboard.text = "phone"
        #expect(model.sharePhoneClipboard())
        #expect(!model.sharePhoneClipboard())
        try await wait { engines.made.last?.inputs == [.clipboard("phone")] }

        engines.made.last?.emit(.clipboard("password", isPrivate: true))
        try await wait { model.computerClipboard == "password" }
        #expect(pasteboard.text == "phone")

        engines.made.last?.emit(.clipboard("computer"))
        try await wait { pasteboard.text == "computer" }
        #expect(!model.sharePhoneClipboard())
    }

    @Test func textCopiedOnThePhoneWinsWhenConnecting() async throws {
        let first = model()
        first.sharing.isOn = true
        pasteboard.text = "phone"

        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { engines.made.last?.inputs == [.clipboard("phone")] }
        engines.made.last?.emit(.clipboard("what the computer had"))
        try await wait { model.computerClipboard == "what the computer had" }
        #expect(pasteboard.text == "phone")
    }

    @Test func explainsAClipboardItCannotSend() async throws {
        let model = model()
        model.connect(with: draft(saved: false))
        try await wait { model.controls != nil }
        model.sendPhoneClipboard()
        #expect(model.notice == .phoneClipboardEmpty)
        pasteboard.text = String(repeating: "a", count: RemoteScreenModel.maximumClipboardLength + 1)
        model.typePhoneClipboard()
        #expect(model.notice == .clipboardTooLong)
        #expect(engines.made.last?.inputs.isEmpty == true)
    }

    @Test func asksForWhatEachMethodNeeds() {
        let mac = CredentialDraft(host: Host.samples[0])
        #expect(mac.asksForUsername && !mac.asksForDomain && mac.username == "demo")
        let rdp = CredentialDraft(host: Host.samples[1])
        #expect(rdp.asksForUsername && rdp.asksForDomain)
        var windowsHome = Host.samples[1]
        windowsHome.screen = .vnc(port: .vnc)
        #expect(!CredentialDraft(host: windowsHome).asksForUsername)
        #expect(CredentialDraft(host: windowsHome).credential.username == nil)
    }

    // MARK: Helpers

    private func model(connector: (any HostConnecting)? = nil) -> RemoteScreenModel {
        RemoteScreenModel(
            host: host,
            connector: connector ?? self.connector,
            credentials: credentials,
            engines: [engines],
            unlocker: unlocker(connector: connector ?? self.connector),
            pasteboard: pasteboard,
            defaults: defaults
        )
    }

    private func unlocker(connector: any HostConnecting) -> ScreenUnlocker {
        ScreenUnlocker(
            host: host,
            connector: connector,
            credentials: credentials,
            owner: FakeOwnerAuthenticator()
        )
    }

    private func draft(saved: Bool) -> CredentialDraft {
        var draft = CredentialDraft(host: host)
        draft.username = "ana"
        draft.password = "secret"
        draft.isSaved = saved
        return draft
    }

    private func wait(until condition: () async -> Bool) async throws {
        while await !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }
}

extension RemoteScreenModel {
    fileprivate var controls: ScreenControls? {
        if case .connected(let controls) = phase { controls } else { nil }
    }

    fileprivate var failure: ScreenFailure? {
        if case .failed(let failure) = phase { failure } else { nil }
    }

    fileprivate func isAskingForLogin(wasRejected: Bool) -> Bool {
        if case .needsCredential(wasRejected) = phase { true } else { false }
    }
}

private final class MemoryPasteboard: TextPasteboard {
    var text: String? { didSet { changeCount += 1 } }
    private(set) var changeCount = 1
    private(set) var reads = 0
    var hasText: Bool { text != nil }

    func read() -> String? {
        reads += 1
        return text
    }

    func write(_ text: String) { self.text = text }
}

private struct FailingConnector<Failure: Error>: HostConnecting {
    let error: Failure

    func connect(to host: Host) async throws -> any HostSession { throw error }
}

private final class ScriptedEngines: ScreenEngineProviding {
    private struct State {
        var made: [ScriptedEngine] = []
        var startError: ScreenError?
        var hangsOnStart = false
    }

    private let state = Mutex(State())

    var made: [ScriptedEngine] { state.withLock { $0.made } }
    var startError: ScreenError? {
        get { state.withLock { $0.startError } }
        set { state.withLock { $0.startError = newValue } }
    }
    var hangsOnStart: Bool {
        get { state.withLock { $0.hangsOnStart } }
        set { state.withLock { $0.hangsOnStart = newValue } }
    }

    func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? {
        state.withLock { state in
            let engine = ScriptedEngine(startError: state.startError, hangsOnStart: state.hangsOnStart)
            state.made.append(engine)
            return engine
        }
    }
}

private final class ScriptedEngine: ScreenEngine {
    private struct State {
        var credential: ScreenCredential?
        var inputs: [ScreenInput] = []
        var isStopped = false
    }

    let events: AsyncStream<ScreenEvent>
    private let continuation: AsyncStream<ScreenEvent>.Continuation
    private let state = Mutex(State())
    private let startError: ScreenError?
    private let hangsOnStart: Bool

    init(startError: ScreenError?, hangsOnStart: Bool) {
        self.startError = startError
        self.hangsOnStart = hangsOnStart
        (events, continuation) = AsyncStream.makeStream()
    }

    var credential: ScreenCredential? { state.withLock { $0.credential } }
    var inputs: [ScreenInput] { state.withLock { $0.inputs } }
    var isStopped: Bool { state.withLock { $0.isStopped } }

    func emit(_ event: ScreenEvent) { continuation.yield(event) }

    func start(over tunnel: any Tunnel, credential: ScreenCredential) async throws {
        state.withLock { $0.credential = credential }
        if let startError { throw startError }
        // Like a library that ignores cancellation and ends only when it's told to stop.
        while hangsOnStart {
            if isStopped { throw ScreenError.connectionLost }
            await Task.yield()
        }
        guard let frame = ScreenFrame(size: ScreenSize(width: 64, height: 48)) else {
            throw ScreenError.unsupported
        }
        emit(.resized(frame))
    }

    func send(_ input: ScreenInput) async {
        state.withLock { $0.inputs.append(input) }
    }

    func stop() async {
        state.withLock { $0.isStopped = true }
        continuation.yield(.ended(nil))
        continuation.finish()
    }
}
