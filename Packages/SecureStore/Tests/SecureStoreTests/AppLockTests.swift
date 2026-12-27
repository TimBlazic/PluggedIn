import PluggedInCore
import Synchronization
import Testing

@testable import SecureStore

@MainActor
struct AppLockTests {
    @Test func opensOnlyForTheOwner() async {
        let lock = AppLock(owner: FakeOwnerAuthenticator())
        #expect(lock.state == .locked)
        #expect(!lock.hasBeenUnlocked)
        await lock.unlock()
        #expect(lock.state == .unlocked)
        #expect(lock.hasBeenUnlocked)
    }

    @Test func staysLockedAndSaysWhy() async {
        let lock = AppLock(owner: FakeOwnerAuthenticator(error: .unavailable))
        await lock.unlock()
        #expect(lock.state == .locked)
        #expect(lock.failure == .unavailable)
        #expect(!lock.hasBeenUnlocked)
    }

    @Test func lockingAlsoLocksKeysAndPasswords() async {
        let owner = SlowOwner()
        owner.answer()
        let lock = AppLock(owner: owner)
        await lock.unlock()
        lock.lock()
        #expect(lock.state == .locked)
        #expect(owner.lockCount == 1)
    }

    @Test func anAnswerThatArrivesAfterLockingIsIgnored() async {
        let owner = SlowOwner()
        let lock = AppLock(owner: owner)
        let attempt = Task { await lock.unlock() }
        while lock.state != .unlocking { await Task.yield() }
        lock.lock()
        owner.answer()
        await attempt.value
        #expect(lock.state == .locked)
        #expect(!lock.hasBeenUnlocked)
    }
}

/// Confirms the owner only once told to.
private final class SlowOwner: OwnerAuthenticating {
    private let gate = AsyncStream<Void>.makeStream()
    private let locks = Mutex(0)

    var lockCount: Int { locks.withLock { $0 } }

    func answer() { gate.continuation.finish() }

    func authenticate(reason: String) async throws {
        for await _ in gate.stream {}
    }

    func lock() { locks.withLock { $0 += 1 } }
}
