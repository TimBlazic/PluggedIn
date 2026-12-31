import DesignSystem
import PluggedInCore
import SwiftUI

struct ConnectedScreen: View {
    let model: RemoteScreenModel
    @Bindable var pointer: PointerInput
    @Bindable var sharing: ClipboardSharing
    let controls: ScreenControls

    @Environment(\.verticalBarEdge) private var barEdge
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dismiss) private var dismiss
    @State private var rotation = ScreenRotation()
    @State private var isKeyboardShown = false
    @State private var isHelpShown = false

    init(model: RemoteScreenModel, controls: ScreenControls) {
        self.model = model
        self.controls = controls
        pointer = controls.pointer
        sharing = model.sharing
    }

    private var customSideBar: Bool { height == .compact && barEdge == nil }

    var body: some View {
        #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                screen.toolbar {
                    if barEdge != nil { verticalControls }
                }
            } else {
                screen
            }
        #else
            screen
        #endif
    }

    private var screen: some View {
        ScreenCanvas(model: controls, isKeyboardShown: isKeyboardShown, rotation: rotation)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !customSideBar && (barEdge == nil || isKeyboardShown) {
                    bottomControls.avoidingVerticalFold()
                }
            }
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if customSideBar {
                    ScrollView { sideControls }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                        .defaultScrollAnchor(.center, for: .alignment)
                        .frame(width: 66)
                }
            }
            .background(customSideBar ? .black : .page)
            .toolbarVisibility(customSideBar ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                if width == .compact && barEdge == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Turn sideways", systemImage: "rotate.right") { rotation.turnSideways() }
                    }
                }
            }
            .moreActions { menu }
            .sheet(isPresented: $isHelpShown) { GestureHelp(desktop: controls.desktop) }
            .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
                model.sharePhoneClipboard()
            }
            .onDisappear { rotation.restoreIfNeeded() }
            .task { await model.unlocker.watch() }
    }

    #if compiler(>=6.4)
        @available(iOS 27.1, *)
        @ToolbarContentBuilder
        private var verticalControls: some ToolbarContent {
            let desktop = controls.desktop
            if model.unlocker.isLocked {
                ToolbarItem(placement: .bottomBar) { unlockButton }.visibilityPriority(.high)
            } else if !isKeyboardShown {
                ToolbarItemGroup(placement: .bottomBar) {
                    shortcut(desktop.search, symbol: "magnifyingglass")
                    shortcut(desktop.overview, symbol: "rectangle.3.group")
                    shortcut(desktop.switchApps, symbol: "square.on.square")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    shortcut(desktop.previous, symbol: "chevron.left")
                    shortcut(desktop.next, symbol: "chevron.right")
                }
                .visibilityPriority(.low)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                keyboardButton
                pasteButton
            }
            .visibilityPriority(.high)
        }
    #endif

    private func shortcut(_ action: Shortcut, symbol: String) -> some View {
        Button(action.name, systemImage: symbol) { controls.perform(action) }
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            if isKeyboardShown {
                HStack(spacing: 8) {
                    KeyRow(keyboard: controls.keyboard, platform: model.host.platform)
                    if barEdge == nil { keyboardButton.buttonStyle(.round(52)) }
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
            Button("Turn upright", systemImage: "rotate.left") { rotation.turnUpright() }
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

    @ViewBuilder private var menu: some View {
        Toggle("Trackpad everywhere", isOn: $pointer.isTrackpadOnly)
        Button("Fit to screen", systemImage: "arrow.down.right.and.arrow.up.left") {
            pointer.viewport.fit()
        }
        .disabled(pointer.viewport.zoom == 1)
        Section("Clipboard") {
            Toggle(isOn: $sharing.isOn) {
                Text("Share automatically")
                Text("Both ways while this screen is open")
            }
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
