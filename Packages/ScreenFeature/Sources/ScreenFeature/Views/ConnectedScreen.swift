import DesignSystem
import PluggedInCore
import SwiftUI

struct ConnectedScreen: View {
    let model: RemoteScreenModel
    @Bindable var pointer: PointerInput
    let controls: ScreenControls

    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dismiss) private var dismiss
    @State private var isKeyboardShown = false
    @State private var isHelpShown = false

    init(model: RemoteScreenModel, controls: ScreenControls) {
        self.model = model
        self.controls = controls
        pointer = controls.pointer
    }

    private var isSideways: Bool { height == .compact }

    var body: some View {
        ScreenCanvas(model: controls, isKeyboardShown: isKeyboardShown)
            .overlay(alignment: .bottom) {
                if !isSideways, !isKeyboardShown {
                    Text("Slide here to move the pointer")
                        .textRole(.status)
                        .foregroundStyle(.quietText)
                        .padding(.bottom, 24)
                        .opacity(pointer.hasUsedTrackpad ? 0 : 1)
                        .animation(.easeOut, value: pointer.hasUsedTrackpad)
                        .allowsHitTesting(false)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !isSideways { bottomControls } }
            .safeAreaInset(edge: .trailing, spacing: 0) { if isSideways { sideControls } }
            .background(isSideways ? .black : .page)
            .toolbarVisibility(isSideways ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                Button("Turn sideways", systemImage: "rotate.right") { turn(to: .landscapeRight) }
                Menu("More", systemImage: "ellipsis") { menu }
            }
            .sheet(isPresented: $isHelpShown) { GestureHelp(desktop: controls.desktop) }
            .onDisappear { turn(to: .portrait) }
            .task { await model.unlocker.watch() }
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            if isKeyboardShown {
                HStack(spacing: 8) {
                    KeyRow(keyboard: controls.keyboard, platform: model.host.platform)
                    keyboardButton.buttonStyle(.round(52))
                }
            } else {
                if model.unlocker.isLocked {
                    unlockButton.buttonStyle(.wide(.main))
                } else {
                    DesktopRow(controls: controls)
                }
                HStack(spacing: 10) {
                    Button("Keyboard", systemImage: "keyboard") { isKeyboardShown = true }
                        .buttonStyle(.wide(model.unlocker.isLocked ? .second : .main))
                    pasteButton.buttonStyle(.round(58))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.page)
    }

    private var sideControls: some View {
        VStack(spacing: 0) {
            Button("Leave", systemImage: "xmark") { dismiss() }
            keyboardButton
            pasteButton
            if model.unlocker.isLocked {
                unlockButton
            } else {
                Button(controls.desktop.overview.name, systemImage: "rectangle.3.group") {
                    controls.perform(controls.desktop.overview)
                }
            }
            Button("Turn upright", systemImage: "rotate.left") { turn(to: .portrait) }
            Menu("More", systemImage: "ellipsis") { menu }
        }
        .buttonStyle(.round(50))
        .menuStyle(.button)
        .background(.quietFill, in: .rect(cornerRadius: 30))
        .padding(8)
        .environment(\.colorScheme, .dark)
    }

    private var unlockButton: some View {
        Button(model.unlocker.isWorking ? "Unlocking" : "Unlock", systemImage: "lock.open") {
            Task { await model.unlock() }
        }
        .disabled(model.unlocker.isWorking)
    }

    private var keyboardButton: some View {
        Button(
            isKeyboardShown ? "Hide keyboard" : "Show keyboard",
            systemImage: isKeyboardShown ? "keyboard.chevron.compact.down" : "keyboard"
        ) { isKeyboardShown.toggle() }
    }

    private var pasteButton: some View {
        Button("Paste", systemImage: "doc.on.clipboard") { model.typePhoneClipboard() }
    }

    private func turn(to orientation: UIInterfaceOrientationMask) {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
    }

    @ViewBuilder private var menu: some View {
        Toggle("Trackpad everywhere", isOn: $pointer.isTrackpadOnly)
        Button("Fit to screen", systemImage: "arrow.down.right.and.arrow.up.left") {
            pointer.viewport.fit()
        }
        .disabled(pointer.viewport.zoom == 1)
        Section("Clipboard") {
            Button("Copy from computer", systemImage: "arrow.down.doc") { model.copyComputerClipboard() }
                .disabled(model.computerClipboard == nil)
            Button("Send to computer", systemImage: "arrow.up.doc") { model.sendPhoneClipboard() }
        }
        Menu("Shortcuts", systemImage: "command") {
            ForEach(Shortcut.others(for: model.host.platform)) { shortcut in
                Button(shortcut.name) { controls.perform(shortcut) }
            }
        }
        Button("Gestures", systemImage: "questionmark.circle") { isHelpShown = true }
    }
}
