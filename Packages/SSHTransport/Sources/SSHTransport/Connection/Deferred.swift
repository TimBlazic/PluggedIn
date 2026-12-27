import NIOCore
import PluggedInCore
import Synchronization

/// A result that arrives once, from an event loop, for a single waiting task.
final class Deferred<Value: Sendable>: Sendable {
    private enum State {
        case pending
        case waiting(CheckedContinuation<Value, any Error>)
        case resolved(Result<Value, any Error>)
    }

    private let state = Mutex(State.pending)

    /// Returns `false` if there already was a result, for example because the waiting task was cancelled. The
    /// caller then has to release whatever it wanted to hand over.
    @discardableResult
    func resolve(_ result: Result<Value, any Error>) -> Bool {
        let (isFirst, waiter) = state.withLock { state -> (Bool, CheckedContinuation<Value, any Error>?) in
            switch state {
            case .pending:
                state = .resolved(result)
                return (true, nil)
            case .waiting(let continuation):
                state = .resolved(result)
                return (true, continuation)
            case .resolved:
                return (false, nil)
            }
        }
        waiter?.resume(with: result)
        return isFirst
    }

    func value() async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let result = state.withLock { state -> Result<Value, any Error>? in
                    if case .resolved(let result) = state { return result }
                    state = .waiting(continuation)
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: {
            resolve(.failure(CancellationError()))
        }
    }

    /// Fails with ``HostConnectionError/timedOut`` if there is no result in time.
    func value(within limit: Duration, on eventLoop: any EventLoop) async throws -> Value {
        let timer = eventLoop.scheduleTask(in: TimeAmount(limit)) {
            _ = self.resolve(.failure(HostConnectionError.timedOut))
        }
        defer { timer.cancel() }
        return try await value()
    }
}
