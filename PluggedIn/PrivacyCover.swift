import SwiftUI

/// Hides the app's content in the app switcher.
///
/// It has its own window because a view in the main window can't cover sheets and alerts.
final class PrivacyCover {
    private var window: UIWindow?

    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            isShown ? show() : hide()
        }
    }

    private func show() {
        guard let scene = UIApplication.shared.connectedScenes.lazy.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        window.isHidden = false
        self.window = window
    }

    private func hide() {
        window?.isHidden = true
        window = nil
    }
}

private struct PrivacyCoverView: View {
    var body: some View {
        Image(systemName: "powerplug")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
