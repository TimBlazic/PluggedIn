import Foundation

struct RemoteProcess: Identifiable, Equatable, Sendable {
    let id: Int
    /// When the process started, in the computer's own form. The computer reuses the numbers of ended
    /// processes, so only the number and this together identify one.
    let startMark: String
    let name: String
    /// 100 is one processor core in full use. `nil` if the computer didn't say.
    let cpuPercent: Double?
    let memory: Int64?

    var displayName: String { DisplayText.line(name, limit: 120) }
}

enum ProcessOrder: String, CaseIterable, Identifiable {
    case processor = "Processor"
    case memory = "Memory"
    case name = "Name"

    var id: Self { self }

    func sort(_ processes: [RemoteProcess]) -> [RemoteProcess] {
        processes.sorted { a, b in
            switch self {
            case .processor where a.cpuPercent != b.cpuPercent: (a.cpuPercent ?? -1) > (b.cpuPercent ?? -1)
            case .memory where a.memory != b.memory: (a.memory ?? -1) > (b.memory ?? -1)
            default:
                switch a.name.localizedStandardCompare(b.name) {
                case .orderedSame: a.id < b.id
                case let order: order == .orderedAscending
                }
            }
        }
    }
}
