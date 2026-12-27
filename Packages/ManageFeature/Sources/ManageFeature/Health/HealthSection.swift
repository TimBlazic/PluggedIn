import SwiftUI

struct HealthSection: View {
    let model: HealthModel
    let retry: () -> Void

    var body: some View {
        Section("Health") {
            if let problem = model.problem {
                VStack(alignment: .leading, spacing: 4) {
                    Label(problem.title, systemImage: "exclamationmark.triangle")
                    Text(verbatim: problem.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if problem.canRetry {
                    Button("Try Again", action: retry)
                }
            } else if let reading = model.reading {
                rows(for: reading)
            } else {
                HStack {
                    Text("Reading…")
                    Spacer()
                    ProgressView()
                }
            }
        }
    }

    @ViewBuilder
    private func rows(for reading: HealthReading) -> some View {
        MeterRow(
            title: "Processor",
            value: reading.cpu?.value.formatted(.wholePercent),
            fraction: reading.cpu?.value
        )
        MeterRow(
            title: "Memory",
            value: reading.memory.map {
                "\($0.used.formatted(.byteCount(style: .memory))) of \($0.total.formatted(.byteCount(style: .memory)))"
            },
            fraction: reading.memory?.fraction
        )
        MeterRow(
            title: "Disk",
            value: reading.disk.map { "\(($0.total - $0.used).formatted(.byteCount(style: .file))) free" },
            fraction: reading.disk?.fraction
        )
        if let battery = reading.battery {
            MeterRow(
                title: "Battery",
                value: battery.level.value.formatted(.wholePercent)
                    + (battery.isPluggedIn ? ", plugged in" : ""),
                fraction: battery.level.value
            )
        }
        if let uptime = reading.uptime {
            LabeledContent(
                "Running for",
                value: uptime.duration.formatted(
                    .units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 2)
                )
            )
        }
    }
}

private struct MeterRow: View {
    let title: LocalizedStringKey
    let value: String?
    let fraction: Double?

    var body: some View {
        VStack {
            LabeledContent(title, value: value ?? "Not available")
            if let fraction {
                ProgressView(value: fraction)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
    static var wholePercent: Self { .percent.precision(.fractionLength(0)) }
}
