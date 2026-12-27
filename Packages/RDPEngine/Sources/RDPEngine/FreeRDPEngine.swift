#if FREERDP
    import CFreeRDPBridge
    import Foundation
    import PluggedInCore
    import Synchronization

    /// Shares a screen with FreeRDP.
    ///
    /// FreeRDP blocks while it waits for the network, so each session has a thread of its own. Everything
    /// that touches the session runs there; other threads only leave input in `state` and wake it.
    final class FreeRDPEngine: ScreenEngine {
        let events: AsyncStream<ScreenEvent>
        private let continuation: AsyncStream<ScreenEvent>.Continuation
        private let state = Mutex(State())
        private let desktopSize: ScreenSize
        private let connectTimeout: Duration

        private struct State {
            enum Phase { case idle, connecting, running, over }

            var phase = Phase.idle
            var isStopping = false
            /// Why the engine itself gave up. `nil` if the owner did.
            var cancellation: ScreenError?
            var session: SessionHandle?
            var input: [ScreenInput] = []
            var stopWaiters: [CheckedContinuation<Void, Never>] = []
        }

        /// Other threads may use the pointer to wake or cancel, which FreeRDP allows, and only while it is
        /// in `state`: the session's thread takes it out before it frees the session.
        private struct SessionHandle: @unchecked Sendable {
            let pointer: OpaquePointer
        }

        init(
            desktopSize: ScreenSize = ScreenSize(width: 1920, height: 1080),
            connectTimeout: Duration = .seconds(30)
        ) {
            self.desktopSize = desktopSize
            self.connectTimeout = connectTimeout
            (events, continuation) = AsyncStream.makeStream()
        }

        func start(over tunnel: any Tunnel, credential: ScreenCredential) async throws {
            let mayStart = state.withLock { state in
                guard state.phase == .idle, !state.isStopping else { return false }
                state.phase = .connecting
                return true
            }
            guard mayStart else { throw ScreenError.connectionLost }

            let timeout = Task { [connectTimeout] in
                try await Task.sleep(for: connectTimeout)
                cancelSession(because: .connectionLost)
            }
            defer { timeout.cancel() }

            let result = await withTaskCancellationHandler {
                await withCheckedContinuation { (started: CheckedContinuation<ScreenError?, Never>) in
                    let thread = Thread {
                        self.runSession(over: tunnel, credential: credential) {
                            started.resume(returning: $0)
                        }
                    }
                    thread.name = "RDP session"
                    thread.stackSize = 1 << 20
                    thread.qualityOfService = .userInteractive
                    thread.start()
                }
            } onCancel: {
                cancelSession(because: nil)
            }
            if let result { throw result }
        }

        func send(_ input: ScreenInput) async {
            state.withLock { state in
                guard state.phase == .running, !state.isStopping else { return }
                // A finger moves faster than a slow connection sends, so only the latest position waits.
                if case .pointer(_, let buttons) = input, case .pointer(_, buttons)? = state.input.last {
                    state.input.removeLast()
                }
                state.input.append(input)
                if let session = state.session { RDPSessionWake(session.pointer) }
            }
        }

        func stop() async {
            await withCheckedContinuation { stopped in
                let isOver = state.withLock { state in
                    state.isStopping = true
                    switch state.phase {
                    case .idle, .over:
                        state.phase = .over
                        return true
                    case .connecting:
                        state.stopWaiters.append(stopped)
                        if let session = state.session { RDPSessionCancel(session.pointer) }
                        return false
                    case .running:
                        // The session lets go of the held keys before it ends.
                        state.stopWaiters.append(stopped)
                        if let session = state.session { RDPSessionWake(session.pointer) }
                        return false
                    }
                }
                if isOver {
                    // Has no effect if the session already reported its end.
                    continuation.yield(.ended(nil))
                    continuation.finish()
                    stopped.resume()
                }
            }
        }

        private func cancelSession(because reason: ScreenError?) {
            state.withLock { state in
                guard state.phase == .connecting, !state.isStopping else { return }
                state.isStopping = true
                state.cancellation = reason
                if let session = state.session { RDPSessionCancel(session.pointer) }
            }
        }

        // MARK: - On the session's thread

        private func runSession(
            over tunnel: any Tunnel,
            credential: ScreenCredential,
            started: @escaping (ScreenError?) -> Void
        ) {
            let link = SessionLink(continuation: continuation) { [self] acceptsInput in
                state.withLock { state in
                    guard acceptsInput else {
                        return SessionLink.Pending(input: [], shouldStop: state.isStopping)
                    }
                    defer { state.input = [] }
                    return SessionLink.Pending(input: state.input, shouldStop: state.isStopping)
                }
            }
            let bridge: SocketBridge
            do {
                bridge = try SocketBridge(to: tunnel)
            } catch {
                finish(with: .connectionLost, started: started)
                return
            }
            defer { bridge.close() }
            let session: OpaquePointer
            do {
                session = try link.makeSession(
                    socket: bridge.engineSocket,
                    size: desktopSize,
                    credential: credential
                )
            } catch {
                finish(with: error, started: started)
                return
            }
            let isStopping = state.withLock { state in
                state.session = SessionHandle(pointer: session)
                return state.isStopping
            }

            let connected = isStopping ? RDPOutcome.cancelled : RDPSessionConnect(session)
            var error = ScreenError(connected)
            if connected == .success {
                state.withLock { $0.phase = .running }
                started(nil)
                // The owner may have stopped just as the login finished.
                RDPSessionWake(session)
                error = ScreenError(RDPSessionRun(session))
            }

            state.withLock { $0.session = nil }
            RDPSessionFree(session)
            finish(with: error, started: connected == .success ? nil : started)
        }

        private func finish(with error: ScreenError?, started: ((ScreenError?) -> Void)?) {
            let (waiters, cancellation) = state.withLock { state in
                state.phase = .over
                defer { state.stopWaiters = [] }
                return (state.stopWaiters, state.cancellation)
            }
            let error = error ?? cancellation
            continuation.yield(.ended(error))
            continuation.finish()
            started?(error ?? .connectionLost)
            for waiter in waiters { waiter.resume() }
        }
    }

    extension ScreenError {
        fileprivate init?(_ outcome: RDPOutcome) {
            switch outcome {
            case .loginRejected: self = .authenticationFailed
            case .unsupported: self = .unsupported
            case .success, .signedOut, .cancelled: return nil
            case .lost: self = .connectionLost
            }
        }
    }
#endif
