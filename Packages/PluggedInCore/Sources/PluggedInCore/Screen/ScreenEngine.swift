/// Speaks one screen sharing protocol. An engine serves a single connection and is then thrown away.
public protocol ScreenEngine: Sendable {
    /// Everything that happens on the connection, for a single reader. It finishes after
    /// ``ScreenEvent/ended(_:)``.
    var events: AsyncStream<ScreenEvent> { get }

    /// Returns once the computer accepted the login.
    ///
    /// - Throws: ``ScreenError``
    func start(over tunnel: any Tunnel, credential: ScreenCredential) async throws
    func send(_ input: ScreenInput) async
    func stop() async
}

/// Creates engines, so the screen feature doesn't depend on any protocol library.
public protocol ScreenEngineProviding: Sendable {
    /// Returns `nil` if this provider doesn't support the method.
    func makeEngine(for method: ScreenMethod) -> (any ScreenEngine)?
}

public enum ScreenEvent: Sendable {
    /// The first frame, and every frame that follows a change in size.
    case resized(ScreenFrame)
    /// New content in part of the picture.
    case updated(ScreenFrame, changed: [ScreenRect])
    /// The computer's clipboard now holds this text. It is private when the program that copied it said so,
    /// as password managers do.
    case clipboard(String, isPrivate: Bool = false)
    /// The connection is over. `nil` means it was closed on purpose.
    case ended(ScreenError?)
}

public enum ScreenError: Error, Equatable, Sendable {
    case authenticationFailed
    case unsupported
    case connectionLost
}
