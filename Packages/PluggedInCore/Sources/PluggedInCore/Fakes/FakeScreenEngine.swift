#if DEBUG
    import Synchronization

    /// Shows one still gray picture and records the input it receives.
    public final class FakeScreenEngine: ScreenEngine {
        public let events: AsyncStream<ScreenEvent>
        private let continuation: AsyncStream<ScreenEvent>.Continuation
        private let inputs = Mutex<[ScreenInput]>([])
        private let size: ScreenSize

        public init(size: ScreenSize = ScreenSize(width: 1280, height: 800)) {
            self.size = size
            (events, continuation) = AsyncStream.makeStream()
        }

        public var receivedInput: [ScreenInput] { inputs.withLock { $0 } }

        public func start(over tunnel: any Tunnel, credential: ScreenCredential) async throws {
            guard let frame = ScreenFrame(size: size) else { throw ScreenError.unsupported }
            frame.surface.lock(options: [], seed: nil)
            frame.surface.baseAddress.initializeMemory(
                as: UInt8.self,
                repeating: 0x80,
                count: frame.surface.allocationSize
            )
            frame.surface.unlock(options: [], seed: nil)
            continuation.yield(.resized(frame))
        }

        public func send(_ input: ScreenInput) async {
            inputs.withLock { $0.append(input) }
        }

        public func stop() async {
            continuation.yield(.ended(nil))
            continuation.finish()
        }
    }

    public struct FakeScreenEngineProvider: ScreenEngineProviding {
        public init() {}
        public func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)? { FakeScreenEngine() }
    }
#endif
