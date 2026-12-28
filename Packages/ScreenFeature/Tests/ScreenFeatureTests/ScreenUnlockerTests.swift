import Foundation
import PluggedInCore
import Synchronization
import Testing

@testable import ScreenFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenUnlockerTests {
    private let host = Host.samples[0]
    private let mac = FakeMac()
    private let credentials = InMemoryCredentialStore()
    private let screen = TypedKeys()

    private static let password: [ScreenInput] = [
        .text("secret"), .key(.returnKey, isDown: true), .key(.returnKey, isDown: false),
    ]

    @Test func typesThePasswordOnTheLockScreen() async {
        await save(username: "ana")
        #expect(await unlock() == nil)
        #expect(screen.keys.suffix(3) == Self.password)
        #expect(!mac.isLocked)
    }

    @Test func acceptsTheFullNameInAnyCase() async {
        await save(username: "ana novak")
        #expect(await unlock() == nil)
    }

    /// The password would end up in whatever app is open.
    @Test func typesNothingWhenTheMacIsNotLocked() async {
        await save(username: "ana")
        mac.isLocked = false
        #expect(await unlock() == .notLocked)
        #expect(!screen.hasPassword)
    }

    @Test func typesNothingWhenTheMacUnlocksWhileItWaits() async {
        await save(username: "ana")
        let unlocker = unlocker { [mac] _ in mac.isLocked = false }
        #expect(await unlocker.unlock(send: screen.add) == .notLocked)
        #expect(!screen.hasPassword)
    }

    @Test(arguments: [
        CommandResult(exitStatus: 1), CommandResult(exitStatus: 0),
        CommandResult(exitStatus: 0, standardOutput: Data("locked".utf8)),
        FakeMac.answer(isLocked: true, isLoggedIn: false),
        FakeMac.answer(isLocked: true, isOnDisplay: false),
    ])
    func typesNothingWhenTheLockIsUnclear(answer: CommandResult) async {
        await save(username: "ana")
        mac.fixedAnswer = answer
        #expect(await unlock() == .unknownState)
        #expect(!screen.hasPassword)
    }

    @Test func typesNothingOnAnotherAccountsLockScreen() async {
        await save(username: "bor")
        #expect(await unlock() == .otherAccount)
        #expect(!screen.hasPassword)
    }

    @Test func needsAnAccountPassword() async {
        #expect(await unlock() == .noPassword)
        await save(username: nil)
        #expect(await unlock() == .notAnAccount)
        #expect(screen.keys.isEmpty)
    }

    @Test func needsTheOwner() async {
        await save(username: "ana")
        let refused = unlocker(owner: FakeOwnerAuthenticator(error: .failed))
        #expect(await refused.unlock(send: screen.add) == .notConfirmed)
        let cancelled = unlocker(owner: FakeOwnerAuthenticator(error: .cancelled))
        #expect(await cancelled.unlock(send: screen.add) == nil)
        #expect(screen.keys.isEmpty)
    }

    @Test func asksForTheOwnerEveryTime() async {
        await save(username: "ana")
        let owner = CountingOwner()
        let unlocker = unlocker(owner: owner)
        _ = await unlocker.unlock(send: screen.add)
        mac.isLocked = true
        _ = await unlocker.unlock(send: screen.add)
        #expect(owner.prompts == 2)
    }

    @Test func saysWhenTheMacStaysLocked() async {
        await save(username: "ana")
        mac.acceptsPassword = false
        #expect(await unlock() == .stillLocked)
        #expect(screen.keys.count { $0 == .text("secret") } == 1)
    }

    @Test func stopsWhenTheScreenIsClosed() async {
        await save(username: "ana")
        #expect(await unlocker().unlock { _ in false } == nil)
        #expect(mac.isLocked)
    }

    @Test func followsTheLock() async throws {
        let unlocker = unlocker { _ in try await Task.sleep(for: .milliseconds(1)) }
        let watching = Task { await unlocker.watch() }
        while !unlocker.isLocked { await Task.yield() }
        mac.isLocked = false
        while unlocker.isLocked { await Task.yield() }
        watching.cancel()
        await watching.value
    }

    // MARK: Helpers

    private func save(username: String?) async {
        await credentials.setScreenCredential(
            ScreenCredential(username: username, password: Secret("secret")),
            for: host.id
        )
    }

    private func unlock() async -> ScreenUnlocker.Problem? {
        await unlocker().unlock { keys in
            if keys == Self.password { mac.enterPassword() }
            return screen.add(keys)
        }
    }

    private func unlocker(
        owner: any OwnerAuthenticating = FakeOwnerAuthenticator(),
        pause: @escaping @Sendable (Duration) async throws -> Void = { _ in }
    ) -> ScreenUnlocker {
        ScreenUnlocker(
            host: host,
            connector: FakeHostConnector { [mac] _, _ in mac.answer() },
            credentials: credentials,
            owner: owner,
            pause: pause
        )
    }
}

@MainActor
private final class TypedKeys {
    private(set) var keys: [ScreenInput] = []

    var hasPassword: Bool { keys.contains(.text("secret")) }

    func add(_ keys: [ScreenInput]) -> Bool {
        self.keys += keys
        return true
    }
}

private final class FakeMac: Sendable {
    private struct State {
        var isLocked = true
        var acceptsPassword = true
        var fixedAnswer: CommandResult?
    }

    private let state = Mutex(State())

    var isLocked: Bool {
        get { state.withLock { $0.isLocked } }
        set { state.withLock { $0.isLocked = newValue } }
    }
    var acceptsPassword: Bool {
        get { state.withLock { $0.acceptsPassword } }
        set { state.withLock { $0.acceptsPassword = newValue } }
    }
    var fixedAnswer: CommandResult? {
        get { state.withLock { $0.fixedAnswer } }
        set { state.withLock { $0.fixedAnswer = newValue } }
    }

    func enterPassword() { if acceptsPassword { isLocked = false } }

    func answer() -> CommandResult { fixedAnswer ?? Self.answer(isLocked: isLocked) }

    /// What `plutil` prints for one session.
    static func answer(isLocked: Bool, isLoggedIn: Bool = true, isOnDisplay: Bool = true) -> CommandResult {
        let lock = isLocked ? "<key>CGSSessionScreenIsLocked</key><true/>" : ""
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><array><dict>
            \(lock)
            <key>kCGSSessionOnConsoleKey</key><\(isOnDisplay)/>
            <key>kCGSessionLoginDoneKey</key><\(isLoggedIn)/>
            <key>kCGSSessionUserNameKey</key><string>ana</string>
            <key>kCGSessionLongUserNameKey</key><string>Ana Novak</string>
            </dict></array></plist>
            """
        return CommandResult(exitStatus: 0, standardOutput: Data(xml.utf8))
    }
}

private final class CountingOwner: OwnerAuthenticating {
    private let state = Mutex((prompts: 0, isConfirmed: false))

    var prompts: Int { state.withLock { $0.prompts } }

    func authenticate(reason: String) async throws {
        state.withLock { state in
            if !state.isConfirmed { state.prompts += 1 }
            state.isConfirmed = true
        }
    }

    func lock() { state.withLock { $0.isConfirmed = false } }
}
