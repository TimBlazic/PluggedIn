import SecureStore
import SwiftUI

/// Hides the app's content while the app is locked and in the app switcher.
///
/// It has its own window because a view in the main window can't cover sheets and alerts.
final class PrivacyCover {
    private let lock: AppLock
    private var window: UIWindow?
    private weak var coveredWindow: UIWindow?

    init(lock: AppLock) {
        self.lock = lock
    }

    /// - Parameter blocksInput: Also takes the keyboard away, because a hardware keyboard would otherwise
    ///   keep typing into the screen behind the cover.
    func show(blocksInput: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.lazy.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let window = window ?? makeWindow(in: scene)
        self.window = window
        window.isHidden = false
        if blocksInput, !window.isKeyWindow {
            coveredWindow = scene.keyWindow
            coveredWindow?.endEditing(true)
            window.makeKey()
        }
    }

    /// The app can be used at once, while the old window fades away. Covering it again makes a new one.
    func hide() {
        guard let window else { return }
        self.window = nil
        window.isUserInteractionEnabled = false
        if window.isKeyWindow { coveredWindow?.makeKey() }
        UIView.animate(withDuration: 0.25) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
        }
    }

    private func makeWindow(in scene: UIWindowScene) -> UIWindow {
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: LockView(lock: lock))
        return window
    }
}
