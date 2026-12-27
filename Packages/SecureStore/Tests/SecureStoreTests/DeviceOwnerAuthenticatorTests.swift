import LocalAuthentication
import PluggedInCore
import Synchronization
import Testing

@testable import SecureStore

struct DeviceOwnerAuthenticatorTests {
    @Test func asksOnceUntilLocked() async throws {
        let prompts = Mutex(0)
        let owner = DeviceOwnerAuthenticator { _, _ in prompts.withLock { $0 += 1 } }
        async let first: Void = owner.authenticate(reason: "a")
        async let second: Void = owner.authenticate(reason: "b")
        _ = try await (first, second)
        try await owner.authenticate(reason: "c")
        #expect(prompts.withLock { $0 } == 1)

        owner.lock()
        try await owner.authenticate(reason: "d")
        #expect(prompts.withLock { $0 } == 2)
    }

    @Test func asksAgainAfterAFailure() async throws {
        let prompts = Mutex(0)
        let owner = DeviceOwnerAuthenticator { _, _ in
            let count = prompts.withLock { prompts in
                prompts += 1
                return prompts
            }
            if count == 1 { throw LAError(.authenticationFailed) }
        }
        await #expect(throws: OwnerAuthenticationError.failed) { try await owner.authenticate(reason: "a") }
        try await owner.authenticate(reason: "b")
    }

    @Test func aPromptThatOutlivesALockDoesNotCount() async throws {
        let (gate, open) = AsyncStream<Void>.makeStream()
        let (started, start) = AsyncStream<Void>.makeStream()
        let owner = DeviceOwnerAuthenticator { _, _ in
            start.finish()
            await Task.detached { for await _ in gate {} }.value
        }
        let attempt = Task { try await owner.authenticate(reason: "a") }
        for await _ in started {}
        owner.lock()
        open.finish()
        await #expect(throws: OwnerAuthenticationError.cancelled) { try await attempt.value }
    }

    @Test(arguments: [
        (LAError.Code.userCancel, OwnerAuthenticationError.cancelled),
        (.systemCancel, .cancelled),
        (.invalidContext, .cancelled),
        (.passcodeNotSet, .unavailable),
        (.authenticationFailed, .failed),
        (.biometryLockout, .failed),
    ])
    func explainsSystemErrors(_ code: LAError.Code, _ expected: OwnerAuthenticationError) {
        #expect(OwnerAuthenticationError(LAError(code)) == expected)
    }
}
