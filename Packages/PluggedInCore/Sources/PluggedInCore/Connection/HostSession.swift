import Foundation

public protocol HostConnecting: Sendable {
    /// Connects and logs in with this device's key.
    ///
    /// The host key is checked against ``HostTrustStore`` before any credential is offered.
    ///
    /// - Throws: ``HostTrustError``, ``HostConnectionError``, or ``OwnerAuthenticationError`` if this device's key
    ///   can't be used, for example because the owner cancelled Face ID.
    func connect(to host: Host) async throws -> any HostSession
}

/// One authenticated SSH connection. Everything the app does with a computer goes through it.
///
/// Several features share a session, so a feature closes the channels it opened and leaves the session open.
/// ``SessionPool`` closes sessions.
public protocol HostSession: Sendable {
    /// Runs a command and returns its result, whatever the exit status.
    func run(_ command: RemoteCommand) async throws -> CommandResult
    /// Opens a terminal.
    ///
    /// - Parameter command: What to run in it, or `nil` for the owner's own shell.
    func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel
    /// Forwards to a port the computer listens on locally.
    func openTunnel(to port: NetworkPort) async throws -> any Tunnel
    func openFiles() async throws -> any RemoteFileSystem

    /// Returns when the connection has ended, for whatever reason. Returns at once if it already has.
    func waitUntilClosed() async
    func close() async
}

extension HostSession {
    public func openShell(size: TerminalSize) async throws -> any ShellChannel {
        try await openShell(size: size, running: nil)
    }
}

public enum HostConnectionError: Error, Equatable, Sendable {
    case unreachable
    case timedOut
    case authenticationFailed
    /// The computer turned down a channel, for example because SFTP or port forwarding is off.
    case channelRefused
    case outputTooLarge
    case closed
}

public enum HostReachability: Sendable {
    case online
    case offline
}

public protocol HostReachabilityChecking: Sendable {
    /// Checks whether the SSH port answers. It doesn't log in, so it never asks for Face ID.
    func reachability(of host: Host) async -> HostReachability
}
