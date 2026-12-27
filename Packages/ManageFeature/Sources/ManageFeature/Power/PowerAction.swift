enum PowerAction: String, CaseIterable, Identifiable, Sendable {
    case lock
    case sleep
    case restart
    case shutDown

    var id: Self { self }

    var title: String {
        switch self {
        case .lock: "Lock"
        case .sleep: "Sleep"
        case .restart: "Restart"
        case .shutDown: "Shut Down"
        }
    }

    var symbol: String {
        switch self {
        case .lock: "lock"
        case .sleep: "moon"
        case .restart: "arrow.clockwise"
        case .shutDown: "power"
        }
    }

    /// Whether the connection normally ends before the computer can answer.
    var endsConnection: Bool { self != .lock }
}
