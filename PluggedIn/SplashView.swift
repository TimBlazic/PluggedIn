import DesignSystem
import PluggedInCore
import SecureStore
import SwiftUI

/// What the owner sees when the app starts: the socket, whose slots turn once the app is unlocked, and then the
/// way through one of them. The content doesn't exist before that.
///
/// It waits until the app is active again, because the Face ID prompt covers it and holds up its animation.
struct SplashView<Content: View>: View {
    let lock: AppLock
    /// From here on the content exists and has to be covered while the app is locked or inactive.
    @Binding var hasOpened: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var socket = SocketShape(scale: 0, turn: 0)
    @State private var screen = CGSize.zero
    @State private var isNameShown = false
    @State private var isContentShown = false
    @State private var isDone = false
    @State private var hasArrived = false

    var body: some View {
        ZStack {
            if !isDone {
                LogoPage(socket: socket) {
                    if let failure = lock.failure {
                        LockMessage(failure: failure, lock: lock)
                    } else {
                        name
                    }
                }
                .onGeometryChange(for: CGSize.self, of: \.size) { screen = $0 }
                .contentShape(.rect)
                .onTapGesture(perform: skip)
            }
            if hasOpened {
                content()
                    .scaleEffect(isContentShown || reducesMotion ? 1 : 0.96)
                    .opacity(isContentShown ? 1 : 0)
                    .accessibilityHidden(!isDone)
            }
        }
        .background(.page)
        .task {
            // Starting the app keeps it busy at first, and the animation would skip its beginning.
            await Self.untilIdle()
            arrive()
        }
        .task(id: canOpen) {
            if canOpen { await open() }
        }
    }

    private var canOpen: Bool { hasArrived && scenePhase == .active && lock.state == .unlocked }

    private var name: some View {
        Text(verbatim: "Plugged In")
            .font(.system(size: 30, weight: .semibold))
            .tracking(-1.2)
            .opacity(isNameShown ? 1 : 0)
            .offset(y: isNameShown ? 0 : 8)
            .accessibilityHidden(true)
    }

    private func arrive() {
        if reducesMotion {
            socket = SocketShape()
            hasArrived = true
        } else {
            withAnimation(
                .timingCurve(0.2, 0.9, 0.2, 1, duration: 0.35),
                { socket.scale = 1 },
                completion: { hasArrived = true }
            )
        }
    }

    private func open() async {
        guard !hasOpened else { return }
        hasOpened = true
        // Creating the content takes a moment too.
        await Self.untilIdle()
        guard !isDone else { return }
        if reducesMotion {
            withAnimation(.easeInOut(duration: 0.3), { isContentShown = true }, completion: finish)
            return
        }
        withAnimation(.timingCurve(0.3, 1.4, 0.4, 1, duration: 0.35)) { socket.turn = 1 }
        withAnimation(.easeOut(duration: 0.3).delay(0.15)) { isNameShown = true }
        try? await Task.sleep(for: .seconds(0.75))
        guard !isDone else { return }
        withAnimation(.easeIn(duration: 0.1)) { isNameShown = false }
        withAnimation(.timingCurve(0.7, 0, 0.3, 1, duration: 0.45).delay(0.05)) {
            socket.zoom = SocketShape.zoom(toFill: screen, diameter: LogoPage<EmptyView>.diameter)
        }
        withAnimation(
            .timingCurve(0.2, 0.9, 0.2, 1, duration: 0.35).delay(0.35),
            { isContentShown = true },
            completion: finish
        )
    }

    /// Waits until the screen refreshes on time twice in a row, or for half a second.
    private static func untilIdle() async {
        var onTime = 0
        let end = ContinuousClock.now + .milliseconds(500)
        while onTime < 2, ContinuousClock.now < end {
            let start = ContinuousClock.now
            try? await Task.sleep(for: .milliseconds(16))
            onTime = ContinuousClock.now - start < .milliseconds(30) ? onTime + 1 : 0
        }
    }

    private func skip() {
        guard hasOpened, !isDone else { return }
        withAnimation(.easeOut(duration: 0.15), { isContentShown = true }, completion: finish)
    }

    private func finish() {
        guard !isDone else { return }
        isDone = true
        AccessibilityNotification.ScreenChanged().post()
    }
}

#if DEBUG
    #Preview {
        @Previewable @State var hasOpened = false
        let lock = AppLock(owner: FakeOwnerAuthenticator())
        SplashView(lock: lock, hasOpened: $hasOpened) {
            Text(verbatim: "Home").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await lock.unlock() }
    }
#endif
