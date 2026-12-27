import DesignSystem
import SwiftUI

/// One tap for everything the three finger swipes do, and for finding and switching apps.
struct DesktopRow: View {
    let controls: ScreenControls

    private var desktop: DesktopShortcuts { controls.desktop }

    var body: some View {
        HStack(spacing: 0) {
            button(desktop.search, symbol: "magnifyingglass")
            button(desktop.previous, symbol: "chevron.left")
            Button {
                controls.perform(desktop.overview)
            } label: {
                Text(desktop.overview.name)
                    .textRole(.status)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(.rect)
            }
            .layoutPriority(1)
            button(desktop.next, symbol: "chevron.right")
            button(desktop.switchApps, symbol: "square.on.square")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.ink)
        .padding(.horizontal, 6)
        .background(.quietFill, in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func button(_ shortcut: Shortcut, symbol: String) -> some View {
        Button {
            controls.perform(shortcut)
        } label: {
            Image(systemName: symbol)
                .textRole(.status)
                .frame(width: 52, height: 52)
                .contentShape(.rect)
        }
        .accessibilityLabel(shortcut.name)
    }
}
