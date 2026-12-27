import PluggedInCore
import SwiftUI

/// The keys a phone's keyboard doesn't have.
struct KeyRow: View {
    let keyboard: KeyboardInput
    let platform: HostPlatform

    var body: some View {
        ScrollView(.horizontal) {
            KeyRowContent(keyboard: keyboard, platform: platform)
        }
        .scrollIndicators(.hidden)
        .background(.bar)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

private struct KeyRowContent: View {
    let keyboard: KeyboardInput
    let platform: HostPlatform

    var body: some View {
        HStack(spacing: 6) {
            key("Escape", text: "esc", .escape)
            ForEach(KeyboardInput.modifiers, id: \.self) { modifier in
                let isPicked = keyboard.picked.contains(modifier)
                Button {
                    keyboard.toggle(modifier)
                } label: {
                    Text(platform.symbol(for: modifier)).keyCap(isPicked: isPicked)
                }
                .accessibilityLabel(platform.name(for: modifier))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
            key("Tab", text: "tab", .tab)
            key("Left", symbol: "arrow.left", .left)
            key("Up", symbol: "arrow.up", .up)
            key("Down", symbol: "arrow.down", .down)
            key("Right", symbol: "arrow.right", .right)
            key("Forward delete", symbol: "delete.right", .forwardDelete)
            key("Home", text: "home", .home)
            key("End", text: "end", .end)
            key("Page up", text: "pg up", .pageUp)
            key("Page down", text: "pg dn", .pageDown)
            ForEach(1...12, id: \.self) { number in
                key("F\(number)", text: "F\(number)", .function(number))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func key(_ name: String, text: String, _ key: ScreenKey) -> some View {
        Button {
            keyboard.tap(key)
        } label: {
            Text(text).keyCap()
        }
        .accessibilityLabel(name)
    }

    private func key(_ name: String, symbol: String, _ key: ScreenKey) -> some View {
        Button {
            keyboard.tap(key)
        } label: {
            Image(systemName: symbol).keyCap()
        }
        .accessibilityLabel(name)
        .buttonRepeatBehavior(.enabled)
    }
}

extension View {
    fileprivate func keyCap(isPicked: Bool = false) -> some View {
        font(.callout)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(isPicked ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(
                isPicked ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary),
                in: .rect(cornerRadius: 10)
            )
            .contentShape(.rect)
    }
}

extension HostPlatform {
    fileprivate func symbol(for modifier: ScreenKey) -> String {
        guard self == .macOS else { return name(for: modifier).lowercased() }
        return switch modifier {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        default: "⌘"
        }
    }

    fileprivate func name(for modifier: ScreenKey) -> String {
        switch modifier {
        case .control: self == .macOS ? "Control" : "Ctrl"
        case .option: self == .macOS ? "Option" : "Alt"
        case .shift: "Shift"
        default: self == .macOS ? "Command" : self == .windows ? "Win" : "Super"
        }
    }
}
