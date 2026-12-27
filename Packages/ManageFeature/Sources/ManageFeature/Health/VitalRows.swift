import DesignSystem
import SwiftUI

struct VitalRows: View {
    /// `nil` until the computer answered.
    let reading: HealthReading?

    var body: some View {
        ValueRow("Processor", value: text(reading?.cpu?.value.formatted(.wholePercent)))
        ValueRow(
            "Memory",
            value: text(
                reading?.memory.map {
                    "\($0.used.formatted(.byteCount(style: .memory))) of \($0.total.formatted(.byteCount(style: .memory)))"
                }
            )
        )
        ValueRow(
            "Storage",
            value: text(
                reading?.disk.map { "\(($0.total - $0.used).formatted(.byteCount(style: .file))) free" }
            )
        )
        if let battery = reading?.battery {
            ValueRow(
                "Battery",
                value: battery.level.value.formatted(.wholePercent)
                    + (battery.isPluggedIn ? ", plugged in" : "")
            )
        }
    }

    private func text(_ value: String?) -> String {
        reading == nil ? "…" : value ?? "Not available"
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
    static var wholePercent: Self { .percent.precision(.fractionLength(0)) }
}
