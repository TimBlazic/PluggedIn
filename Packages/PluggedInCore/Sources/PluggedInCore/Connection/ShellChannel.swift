import Foundation

/// An interactive shell. It closes when the shell exits or ``close()`` is called.
public protocol ShellChannel: Sendable {
    /// Raw terminal output, for a single reader. The stream finishes when the shell exits and throws
    /// ``HostConnectionError`` if the connection is lost.
    var output: AsyncThrowingStream<Data, any Error> { get }

    func send(_ input: Data) async throws
    func resize(to size: TerminalSize) async throws
    func close() async
}

public struct TerminalSize: Hashable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
    }
}
