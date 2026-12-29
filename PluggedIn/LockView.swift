import DesignSystem
import PluggedInCore
import SecureStore
import SwiftUI

/// The logo, with the way back in if the owner couldn't be confirmed.
struct LockView: View {
    let lock: AppLock
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        LogoPage(socket: SocketShape(turn: lock.state == .unlocked ? 1 : 0)) {
            if let failure = lock.failure { LockMessage(failure: failure, lock: lock) }
        }
        .animation(reducesMotion ? nil : .timingCurve(0.3, 1.4, 0.4, 1, duration: 0.35), value: lock.state)
    }
}

struct LockMessage: View {
    let failure: OwnerAuthenticationError
    let lock: AppLock

    var body: some View {
        VStack(spacing: 16) {
            Text(message)
                .multilineTextAlignment(.center)
            Button("Unlock") { Task { await lock.unlock() } }
                .buttonStyle(.small(.main))
        }
        .padding(.horizontal, 32)
    }

    private var message: LocalizedStringKey {
        switch failure {
        case .cancelled: "Plugged In is locked."
        case .failed: "That didn't work. Try again."
        case .unavailable: "Set a passcode in the Settings app to use Plugged In. It protects your computers."
        }
    }
}

/// The logo slightly above the middle of the screen, with something below it.
struct LogoPage<Content: View>: View {
    let socket: SocketShape
    @ViewBuilder let content: Content

    static var diameter: CGFloat { 123 }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let height = proxy.size.height + insets.top + insets.bottom
            ScrollView {
                // Measured from the screen, so the logo stays still when the content changes.
                VStack(spacing: max(12, height * 109 / 844 - Self.diameter / 2)) {
                    socket
                        .fill(.ink, style: FillStyle(eoFill: true))
                        .frame(width: Self.diameter, height: Self.diameter)
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "Plugged In"))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("logo")
                    content
                }
                .frame(maxWidth: .infinity)
                .padding(.top, max(20, height * 390 / 844 - Self.diameter / 2 - insets.top))
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .avoidingVerticalFold()
        .background(.page)
    }
}

#if DEBUG
    #Preview {
        let lock = AppLock(owner: FakeOwnerAuthenticator(error: .unavailable))
        LockView(lock: lock).task { await lock.unlock() }
    }
#endif
