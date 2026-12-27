import SecureStore
import SwiftUI

@main
struct PluggedInApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel
    @State private var lock: AppLock
    @State private var privacyCover: PrivacyCover
    @State private var hasOpened = false

    init() {
        let dependencies = AppDependencies.forLaunch()
        let lock = AppLock(owner: dependencies.owner)
        _model = State(initialValue: AppModel(dependencies: dependencies))
        _lock = State(initialValue: lock)
        _privacyCover = State(initialValue: PrivacyCover(lock: lock))
    }

    var body: some Scene {
        WindowGroup {
            SplashView(lock: lock, hasOpened: $hasOpened) {
                HomeView(app: model).environment(model).environment(lock)
            }
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .background { lock.lock() }
            updateCover()
            if scenePhase == .active, lock.failure == nil {
                Task { await lock.unlock() }
            }
        }
        .onChange(of: lock.state) { updateCover() }
        .onChange(of: hasOpened) { updateCover() }
    }

    private func updateCover() {
        if !hasOpened {
            // There is nothing to hide yet, and the splash asks to unlock by itself.
            privacyCover.hide()
        } else if lock.state != .unlocked {
            privacyCover.show(blocksInput: true)
        } else if scenePhase != .active {
            privacyCover.show(blocksInput: false)
        } else {
            privacyCover.hide()
        }
    }
}
