import Foundation
import Observation
import PluggedInCore
import Synchronization

/// Keeps one shell open on a computer and decides what its output may ask the phone to do.
@MainActor
@Observable
final class TerminalModel {
    enum Phase: Equatable {
        case connecting
        case connected
        /// The shell exited by itself, for example after `exit`.
        case ended
        /// The connection failed after a shell had been open.
        case lost(TerminalProblem)
        case failed(TerminalProblem)
    }

    private enum Outgoing: Sendable {
        case input(Data)
        case resize(TerminalSize)
    }

    typealias Sleep = @Sendable (Duration) async throws -> Void
    typealias Now = @Sendable () -> ContinuousClock.Instant

    let host: Host
    private(set) var phase = Phase.connecting
    private(set) var modifiers = StickyModifiers()
    /// Where the shell goes on without this connection. `nil` when it ends with the connection.
    private(set) var kept: KeptTerminal?
    /// Whether the shell should outlive the connection, on computers that can do that.
    var keepsRunning: Bool {
        didSet { if keepsRunning != oldValue { startOver() } }
    }
    /// Text the computer asked to put on the clipboard, until the owner decides.
    private(set) var clipboardRequest: ClipboardRequest?
    var linkRequest: LinkRequest?
    var pasteRequest: PasteRequest?

    @ObservationIgnored weak var surface: (any TerminalSurface)?

    private let connector: any HostConnecting
    private let sleep: Sleep
    private let now: Now

    @ObservationIgnored private var size: TerminalSize?
    @ObservationIgnored private var connection: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var outgoing: AsyncStream<Outgoing>.Continuation?
    @ObservationIgnored private var hasOpenedShell = false
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var wasInBackground = false
    @ObservationIgnored private var refusesClipboard = false
    @ObservationIgnored private var retryDelays: ArraySlice<Duration> = []
    @ObservationIgnored private var retryDeadline: ContinuousClock.Instant?

    init(
        host: Host,
        connector: any HostConnecting,
        keepsRunning: Bool = true,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
        now: @escaping Now = { .now }
    ) {
        self.host = host
        self.connector = connector
        self.keepsRunning = keepsRunning
        self.sleep = sleep
        self.now = now
    }

    // MARK: - Connection

    /// The first size starts the connection, so the shell opens with the size the terminal really has.
    func resize(to size: TerminalSize) {
        guard size != self.size else { return }
        let isFirst = self.size == nil
        self.size = size
        if isFirst {
            reconnect()
        } else {
            outgoing?.yield(.resize(size))
        }
    }

    func send(_ input: Data) {
        guard !input.isEmpty else { return }
        outgoing?.yield(.input(input))
    }

    func reconnect() {
        // The shared session may have died without anyone noticing yet, so even the first attempt may repeat.
        allowRetries(after: [.seconds(1)])
        connect()
    }

    /// Closes the shell and leaves the shared session open.
    func stop() {
        isStopped = true
        generation += 1
        connection?.cancel()
        connection = nil
        outgoing = nil
    }

    func resume() {
        guard isStopped else { return }
        isStopped = false
        reconnect()
    }

    private func startOver() {
        guard size != nil, !isStopped else { return }
        stop()
        resume()
    }

    /// Ends the kept terminal and everything that runs in it.
    func end() async {
        guard let kept, let session = try? await connector.connect(to: host) else { return }
        _ = try? await session.run(kept.endCommand)
    }

    func appDidEnterBackground() {
        wasInBackground = true
    }

    /// Asking for Face ID also makes the app inactive for a moment, so only a return from the background counts.
    func appDidBecomeActive() {
        guard wasInBackground else { return }
        wasInBackground = false
        // iOS often reports the lost connection only after the app is back, so a loss shortly after counts too.
        allowRetries(after: [.seconds(1), .seconds(3)])
        switch phase {
        case .lost(let problem) where problem.isTemporary, .failed(let problem) where problem.isTemporary:
            connect()
        case .connecting, .connected, .ended, .lost, .failed:
            break
        }
    }

    private func allowRetries(after delays: ArraySlice<Duration>) {
        retryDelays = delays
        retryDeadline = now() + .seconds(10)
    }

    private func connect() {
        guard connection == nil, !isStopped, size != nil else { return }
        generation += 1
        phase = .connecting
        refusesClipboard = false
        clipboardRequest = nil
        connection = Task { [generation] in await run(generation) }
    }

    private func run(_ generation: Int) async {
        while true {
            let result = await useOneShell(generation)
            guard generation == self.generation else { return }
            guard let delay = nextRetryDelay(after: result) else {
                phase = result
                connection = nil
                return
            }
            phase = .connecting
            try? await sleep(delay)
            guard generation == self.generation else { return }
        }
    }

    private func nextRetryDelay(after result: Phase) -> Duration? {
        let problem: TerminalProblem
        switch result {
        case .connecting, .connected, .ended:
            return nil
        case .lost(let reason):
            // An attempt may take longer than the deadline. It only limits how late a working shell may be lost.
            if phase == .connected, let retryDeadline, now() > retryDeadline { return nil }
            problem = reason
        case .failed(let reason):
            problem = reason
        }
        return problem.isTemporary ? retryDelays.popFirst() : nil
    }

    private func useOneShell(_ generation: Int) async -> Phase {
        do {
            let session = try await connector.connect(to: host)
            let kept = keepsRunning ? try await KeptTerminal.find(on: host, over: session) : nil
            try Task.checkCancellation()
            guard let size else { throw CancellationError() }
            let shell = try await session.openShell(size: size, running: kept?.attachCommand)
            // Leaving the screen while the shell was opening must not leave it running.
            guard generation == self.generation else {
                await Self.close(shell)
                throw CancellationError()
            }
            self.kept = kept
            return await use(shell, openedWith: size, generation)
        } catch {
            let problem = TerminalProblem(error)
            return hasOpenedShell && problem.isTemporary ? .lost(problem) : .failed(problem)
        }
    }

    private func use(_ shell: any ShellChannel, openedWith openedSize: TerminalSize, _ generation: Int) async
        -> Phase
    {
        if hasOpenedShell {
            surface?.show(Array(TerminalReset.sequence.utf8)[...])
        }
        hasOpenedShell = true

        // Bounded, because the computer's output can make the terminal answer without end.
        let (stream, continuation) = AsyncStream.makeStream(
            of: Outgoing.self,
            bufferingPolicy: .bufferingOldest(4096)
        )
        outgoing = continuation
        if let size, size != openedSize {
            continuation.yield(.resize(size))
        }
        phase = .connected

        let sendFailure = SendFailure()
        let writer = Task { [sleep] in
            await Self.write(stream, to: shell, failure: sendFailure, sleep: sleep)
        }
        let readFailure = await Self.read(shell.output) { [weak self] output in
            guard let self, generation == self.generation else { return }
            surface?.show(output)
        }
        writer.cancel()
        if generation == self.generation {
            outgoing = nil
        }
        await Self.close(shell)

        if let failure = readFailure ?? sendFailure.error {
            return .lost(TerminalProblem(failure))
        }
        return .ended
    }

    /// Closes the shell even when the task that used it was cancelled.
    private static func close(_ shell: any ShellChannel) async {
        await Task { await shell.close() }.value
    }

    /// Returns to the main actor between small pieces, so a flood of output can't freeze the app.
    @concurrent
    private nonisolated static func read(
        _ output: AsyncThrowingStream<Data, any Error>,
        show: @MainActor @Sendable (ArraySlice<UInt8>) -> Void
    ) async -> (any Error)? {
        var filter = TerminalOutputFilter()
        do {
            for try await data in output {
                var rest = filter.filter(data)[...]
                while !rest.isEmpty {
                    await show(rest.prefix(16_384))
                    rest = rest.dropFirst(16_384)
                }
            }
            return nil
        } catch {
            return error
        }
    }

    @concurrent
    private nonisolated static func write(
        _ stream: AsyncStream<Outgoing>,
        to shell: any ShellChannel,
        failure: SendFailure,
        sleep: Sleep
    ) async {
        do {
            for await outgoing in stream {
                switch outgoing {
                case .input(let data): try await shell.send(data)
                case .resize(let size): try await shell.resize(to: size)
                }
            }
        } catch {
            // Sending also fails when the shell has just exited. Its output then ends within a moment and cancels
            // this task. Only when it doesn't is the connection broken.
            do { try await sleep(.seconds(1)) } catch { return }
            failure.error = error
            await shell.close()
        }
    }

    // MARK: - Keys

    func tap(_ modifier: KeyModifiers) {
        modifiers.tap(modifier, at: now())
    }

    /// Returns the modifiers for the next key and lets go of those that aren't locked.
    func takeModifiers() -> KeyModifiers {
        // Not touching them otherwise saves drawing the key row again for every typed letter.
        modifiers.isHolding ? modifiers.take() : []
    }

    func press(_ key: TerminalKey) {
        guard let surface else { return }
        surface.send(key.bytes(with: takeModifiers(), in: surface.inputState))
    }

    func type(_ text: String) {
        surface?.insertText(text)
    }

    func hideKeyboard() {
        surface?.hideKeyboard()
    }

    // MARK: - Requests that reach outside the terminal

    func paste(_ text: String) {
        guard let surface, !text.isEmpty else { return }
        if surface.inputState.isBracketedPaste || !text.contains(where: \.isNewline) {
            surface.send(PastedText.bytes(text, isBracketed: surface.inputState.isBracketedPaste))
        } else {
            pasteRequest = PasteRequest(text: text)
        }
    }

    func confirm(_ request: PasteRequest) {
        pasteRequest = nil
        guard let surface else { return }
        // The program may have changed its mind since the question was asked.
        surface.send(PastedText.bytes(request.text, isBracketed: surface.inputState.isBracketedPaste))
    }

    func followLink(_ text: String) {
        guard linkRequest == nil else { return }
        linkRequest = LinkRequest(text)
    }

    /// A program asked to set the clipboard. Later requests are dropped while one waits, so the text can't be
    /// swapped just before the owner taps.
    func computerWantsToCopy(_ content: Data) {
        guard !refusesClipboard, clipboardRequest == nil else { return }
        clipboardRequest = ClipboardRequest(content)
    }

    func takeClipboardRequest() -> ClipboardRequest? {
        defer { clipboardRequest = nil }
        return clipboardRequest
    }

    /// Refuses this and every later request until the next connection.
    func refuseClipboard() {
        refusesClipboard = true
        clipboardRequest = nil
    }
}

private final class SendFailure: Sendable {
    private let state = Mutex<(any Error)?>(nil)

    var error: (any Error)? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}
