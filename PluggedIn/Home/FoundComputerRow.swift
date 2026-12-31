import DesignSystem
import PluggedInCore
import SwiftUI

/// A Mac that iCloud Keychain knows about but that isn't in the list yet.
struct FoundComputerRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let computer: SharedComputer
    let add: () -> Void
    /// `nil` where it can't be hidden.
    var hide: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                MachinePicture(computer.host.shownMachine).frame(width: 100)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(computer.host.name).textRole(.cardName).foregroundStyle(.ink)
                Text("Found in iCloud").textRole(.status).foregroundStyle(.cardText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: add) {
                Text("Add")
                    .textRole(.button)
                    .foregroundStyle(.ink)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(.page, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(computer.host.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 100)
        .background { CardBackground() }
        .clipShape(.rect(cornerRadius: 28))
        .contextMenu {
            if let hide { Button("Hide", systemImage: "eye.slash", action: hide) }
        }
    }
}
