/// A way for a protocol library to reach a port on the computer through SSH.
///
/// The tunnel listens on a random port of the phone's loopback interface, accepts a single connection and
/// then stops listening, so another app has no lasting way in.
public protocol Tunnel: Sendable {
    /// The port to connect to on `127.0.0.1`.
    var localPort: NetworkPort { get }
    func close() async
}
