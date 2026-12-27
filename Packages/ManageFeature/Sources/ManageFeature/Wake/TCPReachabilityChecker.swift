import Foundation
import Network
import PluggedInCore

/// Opens a plain TCP connection to the SSH port and closes it. It sends nothing.
public struct TCPReachabilityChecker: HostReachabilityChecking {
    private let timeout: Duration

    public init(timeout: Duration = .seconds(5)) {
        self.timeout = timeout
    }

    public func reachability(of host: Host) async -> HostReachability {
        guard let port = NWEndpoint.Port(rawValue: host.port.rawValue) else { return .offline }
        let parameters = NWParameters.tcp
        // A proxy would answer for a computer that is off.
        parameters.preferNoProxies = true
        let connection = NWConnection(
            host: NWEndpoint.Host(host.address.rawValue),
            port: port,
            using: parameters
        )
        let (states, continuation) = AsyncStream<NWConnection.State>.makeStream()
        connection.stateUpdateHandler = { continuation.yield($0) }
        connection.start(queue: .global(qos: .utility))
        defer {
            connection.cancel()
            continuation.finish()
        }

        return await withTaskGroup(of: HostReachability.self) { group in
            group.addTask { await Self.outcome(of: states) }
            group.addTask { [timeout] in
                try? await Task.sleep(for: timeout)
                return .offline
            }
            let first = await group.next() ?? .offline
            group.cancelAll()
            return first
        }
    }

    private static func outcome(of states: AsyncStream<NWConnection.State>) async -> HostReachability {
        for await state in states {
            switch state {
            case .ready: return .online
            // The system keeps waiting after a refusal, but nothing listens there.
            case .failed, .cancelled, .waiting(.posix(.ECONNREFUSED)): return .offline
            default: continue
            }
        }
        return .offline
    }
}
