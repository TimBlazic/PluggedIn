import Foundation

/// What a computer reported about itself. A value it didn't report is `nil`.
struct HealthReading: Equatable, Sendable {
    var cpu: Fraction?
    var memory: Usage?
    var disk: Usage?
    var battery: Battery?
    var uptime: Uptime?

    /// Throws if the computer reported nothing at all.
    func checked() throws(ManageError) -> HealthReading {
        guard cpu != nil || memory != nil || disk != nil || uptime != nil else { throw .unexpectedOutput }
        return self
    }
}

/// A share from 0 to 1.
struct Fraction: Equatable, Sendable {
    let value: Double

    init?(_ value: Double) {
        guard value.isFinite else { return nil }
        self.value = min(max(value, 0), 1)
    }
}

/// Bytes used out of a total.
struct Usage: Equatable, Sendable {
    let used: Int64
    let total: Int64

    init?(used: Int64, total: Int64) {
        guard total > 0, (0...total).contains(used) else { return nil }
        self.used = used
        self.total = total
    }

    init?(total: Int64, free: Int64, unit: Int64) {
        guard free >= 0, free <= total, let total = total.scaled(by: unit), let free = free.scaled(by: unit)
        else {
            return nil
        }
        self.init(used: total - free, total: total)
    }

    var fraction: Double { Double(used) / Double(total) }
}

struct Battery: Equatable, Sendable {
    let level: Fraction
    let isPluggedIn: Bool

    init?(percent: Double, isPluggedIn: Bool) {
        guard let level = Fraction(percent / 100) else { return nil }
        self.level = level
        self.isPluggedIn = isPluggedIn
    }
}

struct Uptime: Equatable, Sendable {
    let duration: Duration

    init?(seconds: Double) {
        // A century, so a nonsensical number can't overflow anything.
        guard (0...3_155_760_000).contains(seconds) else { return nil }
        duration = .seconds(seconds)
    }
}

extension Int64 {
    /// Returns `nil` if the result would overflow.
    func scaled(by factor: Int64) -> Int64? {
        let (result, overflow) = multipliedReportingOverflow(by: factor)
        return overflow ? nil : result
    }
}
