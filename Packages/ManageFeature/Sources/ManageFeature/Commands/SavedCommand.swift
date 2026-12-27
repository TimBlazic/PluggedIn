import Foundation
import PluggedInCore

/// A script the owner wrote for one computer.
struct SavedCommand: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var hostID: Host.ID
    var name: String
    var script: String
    var asksFirst = true
}
