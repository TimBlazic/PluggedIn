import DesignSystem
import PluggedInCore
import SwiftUI

struct HostCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let host: Host
    let status: HostStatus
    let canWake: Bool
    let open: () -> Void
    let wake: () -> Void

    var body: some View {
        // "Wake" lies on top instead of inside, because a button in a button can't be pressed on its own.
        Button(action: open) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    MachinePicture(host.shownMachine, isAsleep: status.isLast)
                        .frame(width: 100)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(host.name)
                        .textRole(.cardName)
                        .foregroundStyle(.ink)
                    status.line
                        .textRole(.status)
                        .foregroundStyle(.cardText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if offersWake {
                    WakeLabel(isWaking: status == .waking).hidden()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.cardText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, offersWake ? 14 : 20)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 100)
            .background { CardBackground() }
            .clipShape(.rect(cornerRadius: 28))
            .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if offersWake {
                Button(action: wake) { WakeLabel(isWaking: status == .waking) }
                    .buttonStyle(.plain)
                    .disabled(status == .waking)
                    .accessibilityLabel("Wake \(host.name)")
                    .padding(.trailing, 14)
            }
        }
    }

    private var offersWake: Bool { canWake && (status == .asleep || status == .waking) }
}

private struct WakeLabel: View {
    let isWaking: Bool

    var body: some View {
        Text("Wake")
            .textRole(.button)
            .foregroundStyle(.ink)
            .opacity(isWaking ? 0.35 : 1)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(.page, in: .capsule)
    }
}

extension HostStatus {
    var line: StatusLine {
        switch self {
        case .checking: StatusLine(.off, "Checking")
        case .on(let vitals) where isBusy:
            StatusLine(
                .busy,
                "Busy, processor \((vitals.processor ?? 1).formatted(.percent.precision(.fractionLength(0))))"
            )
        case .on(let vitals):
            StatusLine(
                .on,
                vitals.battery.map { "On, battery \($0.formatted(.percent.precision(.fractionLength(0))))" }
                    ?? "On"
            )
        case .unpaired: StatusLine(.on, "On, not paired")
        case .asleep: StatusLine(.off, "Asleep")
        case .waking: StatusLine(.off, "Waking up")
        case .unreachable: StatusLine(.off, "Can't be reached")
        }
    }
}
