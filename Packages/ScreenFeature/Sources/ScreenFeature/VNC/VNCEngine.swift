import PluggedInCore
import Synchronization

/// Shows a screen shared over VNC, such as by Mac Screen Sharing or TightVNC.
///
/// It is our own small client. The available Swift library depends on a branch instead of a release.
final class VNCEngine: ScreenEngine {
    private enum Phase {
        case idle
        case loggingIn(RFBConnection)
        case running(RFBConnection, isMac: Bool)
        case ended
    }

    private struct State {
        var phase = Phase.idle
        var buttons: PointerButtons = []
        var reading: Task<Void, Never>?
    }

    private static let maximumWheelSteps = 100

    let events: AsyncStream<ScreenEvent>
    private let continuation: AsyncStream<ScreenEvent>.Continuation
    private let state = Mutex(State())
    private let loginTimeout: Duration

    private let reminderInterval: Duration

    init(loginTimeout: Duration = .seconds(30), reminderInterval: Duration = .seconds(1)) {
        self.loginTimeout = loginTimeout
        self.reminderInterval = reminderInterval
        (events, continuation) = AsyncStream.makeStream()
    }

    func start(over tunnel: any Tunnel, credential: ScreenCredential) async throws {
        let connection = RFBConnection(tunnel: tunnel)
        let canStart = state.withLock { state in
            guard case .idle = state.phase else { return false }
            state.phase = .loggingIn(connection)
            return true
        }
        guard canStart else { throw ScreenError.connectionLost }

        let session = RFBSession(connection: connection, reminderInterval: reminderInterval)
        do {
            let server = try await withTimeout(loginTimeout) {
                try await session.logIn(credential)
            }
            let isStillWanted = state.withLock { state in
                guard case .loggingIn = state.phase else { return false }
                state.phase = .running(connection, isMac: server.isMac)
                state.reading = Task { await self.read(session) }
                return true
            }
            guard isStillWanted else { throw RFBError.disconnected }
        } catch {
            let error = (error as? RFBError ?? .disconnected).screenError
            end(error)
            throw error
        }
    }

    func send(_ input: ScreenInput) async {
        let (connection, bytes) = state.withLock { state -> (RFBConnection?, [UInt8]) in
            guard case .running(let connection, let isMac) = state.phase else { return (nil, []) }
            return (connection, Self.messages(for: input, onMac: isMac, buttons: &state.buttons))
        }
        guard let connection, !bytes.isEmpty else { return }
        // If this fails, the reading side notices the end of the connection too and reports it.
        try? await connection.send(bytes)
    }

    func stop() async {
        end(nil)
    }

    private func read(_ session: RFBSession) async {
        do {
            try await session.run { [continuation] in _ = continuation.yield($0) }
        } catch {
            end((error as? RFBError ?? .disconnected).screenError)
        }
    }

    private func end(_ error: ScreenError?) {
        let ended = state.withLock { state -> State? in
            if case .ended = state.phase { return nil }
            defer { state = State(phase: .ended) }
            return state
        }
        guard let ended else { return }
        switch ended.phase {
        case .loggingIn(let connection), .running(let connection, _): connection.cancel()
        case .idle, .ended: break
        }
        ended.reading?.cancel()
        continuation.yield(.ended(error))
        continuation.finish()
    }

    private func withTimeout<Value: Sendable>(
        _ timeout: Duration,
        _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask(operation: work)
            group.addTask {
                try await Task.sleep(for: timeout)
                throw RFBError.timedOut
            }
            defer { group.cancelAll() }
            guard let value = try await group.next() else { throw RFBError.disconnected }
            return value
        }
    }

    private static func messages(
        for input: ScreenInput,
        onMac isMac: Bool,
        buttons: inout PointerButtons
    ) -> [UInt8] {
        switch input {
        case .pointer(let point, let pressed):
            buttons = pressed
            return RFBMessage.pointer(point, buttonMask: pressed.vncMask)
        case .scroll(let point, let horizontal, let vertical):
            // The wheel is four more buttons: up, down, left and right.
            let held = buttons.vncMask
            return wheel(vertical, forward: 1 << 4, backward: 1 << 3, at: point, held: held)
                + wheel(horizontal, forward: 1 << 6, backward: 1 << 5, at: point, held: held)
        case .key(let key, let isDown):
            guard let keysym = VNCKeysym.keysym(for: key, onMac: isMac) else { return [] }
            return RFBMessage.key(keysym, isDown: isDown)
        case .text(let text):
            return text.flatMap(VNCKeysym.keysyms).flatMap {
                RFBMessage.key($0, isDown: true) + RFBMessage.key($0, isDown: false)
            }
        case .clipboard(let text):
            guard text.utf8.count <= RFBSession.maximumClipboardLength else { return [] }
            return isMac ? MacPasteboard.content(text) ?? [] : RFBMessage.clipboard(text)
        }
    }

    private static func wheel(
        _ steps: Int,
        forward: UInt8,
        backward: UInt8,
        at point: ScreenPoint,
        held: UInt8
    ) -> [UInt8] {
        let button = steps > 0 ? forward : backward
        let count = min(steps.magnitude, UInt(maximumWheelSteps))
        return (0..<count).flatMap { _ in
            RFBMessage.pointer(point, buttonMask: held | button) + RFBMessage.pointer(point, buttonMask: held)
        }
    }
}
