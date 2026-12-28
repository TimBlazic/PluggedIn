import DesignSystem
import SwiftUI

/// Keys the iPhone keyboard doesn't have, above it.
struct KeyRow: View {
    @Environment(\.verticalBarEdge) private var barEdge
    let model: TerminalModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                key("esc", label: "Escape") { model.press(.escape) }
                key("tab", label: "Tab") { model.press(.tab) }
                ModifierKey(title: "ctrl", label: "Control", modifier: .control, model: model)
                ModifierKey(title: "alt", label: "Alt", modifier: .alt, model: model)
                arrow("arrow.left", label: "Left", .left)
                arrow("arrow.down", label: "Down", .down)
                arrow("arrow.up", label: "Up", .up)
                arrow("arrow.right", label: "Right", .right)
                key("|", label: "Pipe") { model.type("|") }
                key("/", label: "Slash") { model.type("/") }
                key("~", label: "Tilde") { model.type("~") }
                key("-", label: "Dash") { model.type("-") }
                if barEdge == nil {
                    pasteButton
                        .buttonBorderShape(.roundedRectangle(radius: 8))
                        .tint(.gray)
                    hideKeyboardButton.buttonStyle(KeyStyle())
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .clipped()
        .scrollIndicators(.hidden)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .verticalToolbarItem(placement: .bottomBar, isPresented: barEdge != nil) { pasteButton }
        .verticalToolbarItem(placement: .bottomBar, isPresented: barEdge != nil) { hideKeyboardButton }
    }

    private var pasteButton: some View {
        PasteButton(payloadType: String.self) { strings in
            model.paste(strings.joined(separator: "\n"))
        }
        .labelStyle(.iconOnly)
    }

    private var hideKeyboardButton: some View {
        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down", action: model.hideKeyboard)
            .labelStyle(.iconOnly)
    }

    private func key(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(KeyStyle())
            .accessibilityLabel(label)
    }

    private func arrow(_ symbol: String, label: String, _ key: TerminalKey) -> some View {
        Button {
            model.press(key)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(KeyStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

private struct ModifierKey: View {
    let title: String
    let label: String
    let modifier: KeyModifiers
    let model: TerminalModel

    private var state: StickyModifiers.State { model.modifiers.state(of: modifier) }

    var body: some View {
        Button {
            model.tap(modifier)
        } label: {
            Text(title).underline(state == .locked)
        }
        .buttonStyle(KeyStyle(isHeld: state != .off))
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint("Tap for the next key. Double tap to lock.")
    }

    private var value: String {
        switch state {
        case .off: "Off"
        case .once: "On for the next key"
        case .locked: "Locked"
        }
    }
}

private struct KeyStyle: ButtonStyle {
    var isHeld = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.monospaced())
            .foregroundStyle(isHeld ? Color.black : .white)
            .padding(.horizontal, 6)
            .frame(minWidth: 40, minHeight: 44)
            .background(isHeld ? Color.white : .white.opacity(0.14), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
