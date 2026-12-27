import DesignSystem
import PluggedInCore
import SecureStore
import SwiftUI

/// What the owner sees when the app starts: the socket, whose slots turn once the app is unlocked, and then the
/// way through one of them. The content doesn't exist before that.
struct SplashView<Content: View>: View {
    let lock: AppLock
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var socket = SocketShape(scale: 0, turn: 0)
    @State private var screen = CGSize.zero
    @State private var isNameShown = false
    @State private var isContentShown = false
    @State private var isDone = false
    @State private var arrival = ContinuousClock.now

    private static var arrivalTime: Double { 0.35 }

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
            if lock.hasBeenUnlocked {
                content()
                    .scaleEffect(isContentShown || reducesMotion ? 1 : 0.96)
                    .opacity(isContentShown ? 1 : 0)
            }
        }
        .background(.page)
        .onAppear(perform: arrive)
        .task(id: lock.hasBeenUnlocked) {
            if lock.hasBeenUnlocked { await open() }
        }
    }

    private var name: some View {
        Text(verbatim: "Plugged In")
            .font(.system(size: 30, weight: .semibold))
            .tracking(-1.2)
            .opacity(isNameShown ? 1 : 0)
            .offset(y: isNameShown ? 0 : 8)
            .accessibilityHidden(true)
    }

    private func arrive() {
        arrival = .now
        if reducesMotion {
            socket = SocketShape()
        } else {
            withAnimation(.timingCurve(0.2, 0.9, 0.2, 1, duration: Self.arrivalTime)) { socket.scale = 1 }
        }
    }

    private func open() async {
        // The slots wait until the disc has arrived, when the owner was confirmed before that.
        try? await Task.sleep(until: arrival + .seconds(Self.arrivalTime))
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

    private func skip() {
        guard lock.hasBeenUnlocked, !isDone else { return }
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
        let lock = AppLock(owner: FakeOwnerAuthenticator())
        SplashView(lock: lock) { Text(verbatim: "Home").frame(maxWidth: .infinity, maxHeight: .infinity) }
            .task { await lock.unlock() }
    }
#endif
