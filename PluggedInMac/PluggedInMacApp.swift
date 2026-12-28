import AppKit
import CompanionFeature
import SecureStore
import SwiftUI

/// Lives in the menu bar and opens its window when an iPhone asks to connect.
@main
struct PluggedInMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Plugged In", id: CompanionWindow.id) {
            CompanionView(loginItem: delegate.loginItem)
                .environment(delegate.model)
                .task { await delegate.model.inspect() }
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        MenuBarExtra {
            CompanionMenu()
        } label: {
            MenuBarIcon(delegate: delegate).environment(delegate.model)
        }
    }
}

enum CompanionWindow {
    static let id = "main"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: CompanionModel
    let loginItem: any LoginItem
    /// Set by the menu bar item, because only a view can open a window.
    var openWindow: (() -> Void)? {
        didSet {
            if isWindowWanted { showWindow() }
        }
    }
    private var isWindowWanted = false

    override init() {
        #if DEBUG
            if let scene = UserDefaults.standard.string(forKey: "demo").flatMap(CompanionDemo.Scene.init) {
                model = CompanionDemo.model(scene)
                loginItem = DemoLoginItem()
                super.init()
                return
            }
        #endif
        model = CompanionModel(
            inspector: SystemInspector(),
            exchange: CloudPairingExchange(group: Bundle.main.sharedKeychainGroup),
            owner: DeviceOwnerAuthenticator()
        )
        loginItem = SystemLoginItem()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isLoginItem =
            NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        Task { await model.run() }
        if !isLoginItem { showWindow() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [model] _ in
            Task { await model.inspect() }
        }
    }

    /// Opening the app again is the usual way back to a window that was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // The owner may come back from System Settings.
        Task { await model.inspect() }
    }

    private func showWindow() {
        isWindowWanted = openWindow == nil
        openWindow?()
    }
}

private struct MenuBarIcon: View {
    @Environment(CompanionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

    var body: some View {
        Image("MenuBarIcon")
            .accessibilityLabel("Plugged In")
            .onAppear { delegate.openWindow = open }
            .onChange(of: model.waiting.first?.id) { _, request in
                if request != nil { open() }
            }
    }

    private func open() {
        openWindow(id: CompanionWindow.id)
        NSApp.activate()
    }
}

private struct CompanionMenu: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Plugged In") {
            openWindow(id: CompanionWindow.id)
            NSApp.activate()
        }
        Divider()
        Button("Quit Plugged In") { NSApp.terminate(nil) }
    }
}
