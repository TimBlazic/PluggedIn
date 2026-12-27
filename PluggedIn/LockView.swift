import DesignSystem
import PluggedInCore
import SecureStore
import SwiftUI

struct LockView: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "powerplug")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if let failure = lock.failure {
                Text(message(for: failure))
                    .multilineTextAlignment(.center)
                Button("Unlock") { Task { await lock.unlock() } }
                    .buttonStyle(.small(.main))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .ignoresSafeArea()
    }

    private func message(for failure: OwnerAuthenticationError) -> LocalizedStringKey {
        switch failure {
        case .cancelled: "Plugged In is locked."
        case .failed: "That didn't work. Try again."
        case .unavailable: "Set a passcode in the Settings app to use Plugged In. It protects your computers."
        }
    }
}

#if DEBUG
    #Preview {
        let lock = AppLock(owner: FakeOwnerAuthenticator(error: .unavailable))
        LockView(lock: lock).task { await lock.unlock() }
    }
#endif
