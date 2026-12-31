import Foundation
import Observation
import PluggedInCore

@MainActor
@Observable
final class RemoteScreenModel {
    enum Phase {
        case connecting
        case needsCredential(wasRejected: Bool)
        case connected(ScreenControls)
        case failed(ScreenFailure)
    }

    enum Notice: Equatable {
        case passwordNotRead
        case passwordNotSaved
        case phoneClipboardEmpty
        case clipboardTooLong
        case notUnlocked(ScreenUnlocker.Problem)

        var text: String {
            switch self {
            case .passwordNotRead: "The saved password couldn't be read. Enter it again."
            case .passwordNotSaved: "You're connected, but the password couldn't be saved."
            case .phoneClipboardEmpty: "There's no text on this phone's clipboard."
            case .clipboardTooLong: "The text on the clipboard is too long to send."
            case .notUnlocked(let problem): problem.rawValue
            }
        }
    }

    /// How soon after returning to the app a lost connection counts as lost in the background.
    private static let returnPeriod: Duration = .seconds(15)
    static let maximumClipboardLength = 1024 * 1024

    let host: Host
    let unlocker: ScreenUnlocker
    private(set) var phase = Phase.connecting
    /// The computer's latest clipboard. It stays here until the owner asks for it.
    private(set) var computerClipboard: String?
    let sharing: ClipboardSharing
    var notice: Notice?
    /// The login form as the owner left it, without the password.
    private(set) var draft: CredentialDraft

    private let connector: any HostConnecting
    private let credentials: any CredentialStore
    private let engines: [any ScreenEngineProviding]
    private let pasteboard: any TextPasteboard

    @ObservationIgnored private var attempt: Task<Void, Never>?
    @ObservationIgnored private var input: InputQueue?
    @ObservationIgnored private var returned: ContinuousClock.Instant?

    init(
        host: Host,
        connector: any HostConnecting,
        credentials: any CredentialStore,
        engines: [any ScreenEngineProviding],
        unlocker: ScreenUnlocker,
        pasteboard: any TextPasteboard = SystemPasteboard(),
        defaults: UserDefaults = .standard
    ) {
        self.host = host
        self.unlocker = unlocker
        self.connector = connector
        self.credentials = credentials
        self.engines = engines
        self.pasteboard = pasteboard
        sharing = ClipboardSharing(hostID: host.id, pasteboard: pasteboard, defaults: defaults)
        draft = CredentialDraft(host: host)
    }

    // MARK: Connecting

    /// - Parameter draft: What the owner typed, or `nil` to use the saved login.
    func connect(with draft: CredentialDraft? = nil) {
        let previous = attempt
        previous?.cancel()
        if let draft {
            self.draft = draft
            self.draft.password = ""
        }
        phase = .connecting
        computerClipboard = nil
        attempt = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await run(draft)
        }
    }

    func disconnect() {
        attempt?.cancel()
        attempt = nil
    }

    func wentToBackground() {
        guard case .connected(let controls) = phase else { return }
        controls.pointer.release()
        controls.keyboard.releaseAll()
    }

    /// iOS cuts connections of apps in the background, so coming back shouldn't need a tap.
    func returnedToForeground() {
        returned = .now
        if case .failed(.connectionLost) = phase { connect() }
    }

    private func run(_ draft: CredentialDraft?) async {
        do {
            // The computer proves its identity here, before anyone is asked for a password.
            let session = try await connector.connect(to: host)
            try Task.checkCancellation()
            guard let method = host.screen, let engine = engines.makeEngine(for: method) else {
                throw ScreenError.unsupported
            }
            guard let credential = await credential(from: draft) else {
                return finish(.needsCredential(wasRejected: false))
            }
            let tunnel = try await session.openTunnel(to: method.port)
            let result = await show(
                engine,
                over: tunnel,
                credential: credential,
                saving: draft?.isSaved == true
            )
            await engine.stop()
            await tunnel.close()
            try result.get()
        } catch ScreenError.authenticationFailed {
            finish(.needsCredential(wasRejected: true))
        } catch {
            finish(.failed(ScreenFailure(error)))
        }
    }

    private func credential(from draft: CredentialDraft?) async -> ScreenCredential? {
        if let draft { return draft.credential }
        do {
            return try await credentials.screenCredential(for: host.id)
        } catch {
            if !Task.isCancelled { notice = .passwordNotRead }
            return nil
        }
    }

    private func show(
        _ engine: any ScreenEngine,
        over tunnel: any Tunnel,
        credential: ScreenCredential,
        saving: Bool
    ) async -> Result<Void, any Error> {
        do {
            try await withTaskCancellationHandler {
                try await engine.start(over: tunnel, credential: credential)
            } onCancel: {
                Task { await engine.stop() }
            }
            try Task.checkCancellation()
        } catch {
            return .failure(error)
        }
        if saving { await save(credential) }

        input = InputQueue(engine: engine)
        defer { input = nil }
        for await event in engine.events {
            if let result = handle(event) { return result }
        }
        return .failure(ScreenError.connectionLost)
    }

    /// Returns a result when the event ends the connection.
    private func handle(_ event: ScreenEvent) -> Result<Void, any Error>? {
        guard !Task.isCancelled else { return .failure(CancellationError()) }
        switch event {
        case .resized(let frame):
            if case .connected(let controls) = phase {
                controls.show(frame)
            } else {
                phase = .connected(
                    ScreenControls(frame: frame, platform: host.platform) { [weak self] in
                        self?.input?.add($0)
                    }
                )
                sharing.connected(sentToComputer: sharePhoneClipboard())
            }
        case .updated:
            if case .connected(let controls) = phase { controls.onNewContent() }
        case .clipboard(let text, let isPrivate):
            computerClipboard = text.isEmpty ? nil : text
            if sharing.accepts(text, isPrivate: isPrivate) { copyComputerClipboard() }
        case .ended(let error):
            return .failure(error ?? .connectionLost)
        }
        return nil
    }

    private func save(_ credential: ScreenCredential) async {
        do {
            try await credentials.setScreenCredential(credential, for: host.id)
        } catch {
            notice = .passwordNotSaved
        }
    }

    private func finish(_ outcome: Phase) {
        // A newer attempt, or nobody, is watching.
        guard !Task.isCancelled else { return }
        computerClipboard = nil
        if case .failed(.connectionLost) = outcome, let returned, .now - returned < Self.returnPeriod {
            self.returned = nil
            return connect()
        }
        phase = outcome
    }

    // MARK: Unlocking

    func unlock() async {
        guard case .connected(let controls) = phase, let input else { return }
        // A key that is still held would change what the password becomes.
        controls.keyboard.releaseAll()
        controls.pointer.release()
        let problem = await unlocker.unlock { [weak input] keys in
            guard let input else { return false }
            keys.forEach(input.add)
            return true
        }
        if let problem { notice = .notUnlocked(problem) }
    }

    // MARK: Clipboard

    func copyComputerClipboard() {
        guard let computerClipboard else { return }
        pasteboard.write(computerClipboard)
        sharing.noteExchange(of: computerClipboard)
    }

    /// Puts the phone's text on the computer's clipboard.
    func sendPhoneClipboard() {
        guard let text = phoneClipboard() else { return }
        input?.add(.clipboard(text))
        sharing.noteExchange(of: text)
    }

    /// Sends what was copied on the phone since the last time, if the owner shares the clipboard with this
    /// computer.
    @discardableResult
    func sharePhoneClipboard() -> Bool {
        guard case .connected = phase, sharing.hasNewPhoneText else { return false }
        sendPhoneClipboard()
        return true
    }

    /// Types the phone's text, for places that don't allow pasting and for letters a clipboard can't carry.
    func typePhoneClipboard() {
        guard let text = phoneClipboard() else { return }
        input?.add(.text(text))
    }

    private func phoneClipboard() -> String? {
        guard let text = pasteboard.read(), !text.isEmpty else {
            notice = .phoneClipboardEmpty
            return nil
        }
        guard text.utf8.count <= Self.maximumClipboardLength else {
            notice = .clipboardTooLong
            return nil
        }
        return text
    }
}
