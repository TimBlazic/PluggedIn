import Foundation
import NIOCore
import Synchronization

/// Holds what a channel received until the app asks for it. The channel is read only while this is empty, so a
/// computer that sends without end is slowed down instead of filling the phone's memory.
final class ChannelOutput: Sendable {
    private struct State {
        var buffer = ByteBuffer()
        var end: Result<Void, any Error>?
        var waiter: Deferred<Void>?
    }

    private enum Step {
        case chunk(Data)
        case end(Result<Void, any Error>)
        case wait(Deferred<Void>)
    }

    private static let chunkSize = 64 * 1024

    private let state = Mutex(State())

    func append(_ bytes: ByteBuffer) {
        state.withLock { state in
            guard state.end == nil else { return }
            state.buffer.writeImmutableBuffer(bytes)
            state.buffer.discardReadBytes()
        }
        wake()
    }

    func finish(_ result: Result<Void, any Error>) {
        state.withLock { state in
            if state.end == nil { state.end = result }
        }
        wake()
    }

    func next(from channel: any Channel) async throws -> Data? {
        while true {
            switch nextStep() {
            case .chunk(let data): return data
            case .end(let result):
                try result.get()
                return nil
            case .wait(let waiter):
                channel.read()
                try await waiter.value()
            }
        }
    }

    private func nextStep() -> Step {
        state.withLock { state in
            let count = min(state.buffer.readableBytes, Self.chunkSize)
            if count > 0, let bytes = state.buffer.readBytes(length: count) {
                return .chunk(Data(bytes))
            }
            if let end = state.end { return .end(end) }
            let waiter = Deferred<Void>()
            state.waiter = waiter
            return .wait(waiter)
        }
    }

    private func wake() {
        let waiter = state.withLock { state in
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resolve(.success(()))
    }
}
