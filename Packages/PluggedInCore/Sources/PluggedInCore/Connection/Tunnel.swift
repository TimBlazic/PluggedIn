import Foundation

/// A connection to a port on the computer, through SSH.
///
/// The data stays inside the app. There is no local port that another app on the phone could connect to.
public protocol Tunnel: Sendable {
    /// Waits for more data, for a single reader. Returns `nil` once the computer has ended the connection or
    /// ``close()`` was called, and throws ``HostConnectionError`` if the connection is lost.
    func receive() async throws -> Data?
    func send(_ data: Data) async throws
    func close() async
}
