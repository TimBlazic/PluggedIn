import PluggedInCore
import SwiftUI

struct ConnectedScreen: View {
    let model: RemoteScreenModel
    @Bindable var pointer: PointerInput
    let controls: ScreenControls

    @State private var isKeyboardShown = false
    @State private var isHelpShown = false

    init(model: RemoteScreenModel, controls: ScreenControls) {
        self.model = model
        self.controls = controls
        pointer = controls.pointer
    }

    var body: some View {
        ScreenCanvas(model: controls, isKeyboardShown: isKeyboardShown)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isKeyboardShown {
                    KeyRow(keyboard: controls.keyboard, platform: model.host.platform)
                }
            }
            .background(.black)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(
                        isKeyboardShown ? "Hide keyboard" : "Show keyboard",
                        systemImage: isKeyboardShown ? "keyboard.chevron.compact.down" : "keyboard"
                    ) { isKeyboardShown.toggle() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") { menu }
                }
            }
            .sheet(isPresented: $isHelpShown) { GestureHelp() }
    }

    @ViewBuilder private var menu: some View {
        Picker("Touch", selection: $pointer.mode) {
            Label("Touch", systemImage: "hand.tap").tag(PointerMode.touch)
            Label("Trackpad", systemImage: "rectangle.and.hand.point.up.left").tag(PointerMode.trackpad)
        }
        Button("Fit to screen", systemImage: "arrow.down.right.and.arrow.up.left") {
            pointer.viewport.fit()
        }
        .disabled(pointer.viewport.zoom == 1)
        Section("Clipboard") {
            Button("Copy from computer", systemImage: "arrow.down.doc") { model.copyComputerClipboard() }
                .disabled(model.computerClipboard == nil)
            Button("Send to computer", systemImage: "arrow.up.doc") { model.sendPhoneClipboard() }
            Button("Type on computer", systemImage: "text.cursor") { model.typePhoneClipboard() }
        }
        Menu("Shortcuts", systemImage: "command") {
            ForEach(Shortcut.all(for: model.host.platform)) { shortcut in
                Button(shortcut.name) { controls.keyboard.perform(shortcut.keys) }
            }
        }
        Button("Gestures", systemImage: "questionmark.circle") { isHelpShown = true }
    }
}
