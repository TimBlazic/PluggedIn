import Foundation
import Observation
import PluggedInCore

/// Unlocks a Mac by typing the saved password on its lock screen.
///
/// Typed text goes to whatever is open on the Mac, so the lock is checked right before the password is sent.
@MainActor
@Observable
final class ScreenUnlocker {
    enum Problem: String, Error {
        case notConfirmed = "Couldn't confirm it's you, so nothing was typed."
        case noPassword = """
            Your password isn't saved on this iPhone. Type it on the lock screen. To unlock with one tap next \
            time, turn on "Save on this iPhone" when you log in to the screen.
            """
        case notAnAccount = """
            The saved password belongs to Screen Sharing, not to an account. Type your account's password on \
            the lock screen.
            """
        case unknownState = "Couldn't check whether the Mac is locked, so nothing was typed."
        case notLocked = "The Mac isn't locked, so nothing was typed."
        case otherAccount = "Another account is using this Mac, so nothing was typed."
        case stillLocked = "The password was typed, but the Mac is still locked. Check its lock screen."
    }

    private(set) var isLocked = false
    private(set) var isWorking = false

    private let host: Host
    private let connector: any HostConnecting
    private let credentials: any CredentialStore
    private let owner: any OwnerAuthenticating
    private let pause: @Sendable (Duration) async throws -> Void

    init(
        host: Host,
        connector: any HostConnecting,
        credentials: any CredentialStore,
        owner: any OwnerAuthenticating,
        pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.host = host
        self.connector = connector
        self.credentials = credentials
        self.owner = owner
        self.pause = pause
    }

    /// Follows the lock until the task is cancelled.
    func watch() async {
        guard host.platform == .macOS else { return }
        while !Task.isCancelled {
            if !isWorking { isLocked = await desktop()?.isLocked == true }
            try? await pause(.seconds(5))
        }
    }

    /// - Parameter send: Passes input to the Mac's screen, in order. Returns `false` when the screen is closed.
    /// - Returns: What went wrong, or `nil` when the Mac is unlocked or the owner changed their mind.
    func unlock(send: ([ScreenInput]) -> Bool) async -> Problem? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            try await confirmOwner()
            let (username, password) = try await account()
            // Turns the display on and shows the password field.
            guard send([.key(.shift, isDown: true), .key(.shift, isDown: false)]) else { return nil }
            try await pause(.seconds(1))
            try await checkLock(for: username)
            let login: [ScreenInput] = [
                .text(password), .key(.returnKey, isDown: true), .key(.returnKey, isDown: false),
            ]
            guard send(login) else { return nil }
            try await waitForUnlock()
            return nil
        } catch {
            return error as? Problem
        }
    }

    /// Asks every time, even right after the app was unlocked.
    private func confirmOwner() async throws {
        owner.lock()
        do {
            try await owner.authenticate(reason: "Unlock \(host.name)")
        } catch OwnerAuthenticationError.cancelled {
            throw CancellationError()
        } catch {
            throw Problem.notConfirmed
        }
    }

    private func account() async throws -> (username: String, password: String) {
        let saved: ScreenCredential?
        do {
            saved = try await credentials.screenCredential(for: host.id)
        } catch {
            throw Problem.noPassword
        }
        guard let saved, let password = saved.password.revealText(), !password.isEmpty else {
            throw Problem.noPassword
        }
        guard let username = saved.username else { throw Problem.notAnAccount }
        return (username, password)
    }

    private func checkLock(for username: String) async throws {
        guard let desktop = await desktop() else { throw Problem.unknownState }
        isLocked = desktop.isLocked
        guard desktop.isLocked else { throw Problem.notLocked }
        guard desktop.belongs(to: username) else { throw Problem.otherAccount }
        try Task.checkCancellation()
    }

    private func waitForUnlock() async throws {
        for _ in 0..<6 {
            try await pause(.seconds(1))
            if let desktop = await desktop(), !desktop.isLocked {
                isLocked = false
                return
            }
        }
        throw Problem.stillLocked
    }

    private func desktop() async -> MacDesktop? {
        guard let session = try? await connector.connect(to: host),
            let result = try? await session.run(MacDesktop.command)
        else { return nil }
        return MacDesktop(result)
    }
}
