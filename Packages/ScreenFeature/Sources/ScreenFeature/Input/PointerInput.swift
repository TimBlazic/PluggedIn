import CoreGraphics
import Observation
import PluggedInCore

enum PointerMode: CaseIterable {
    /// A tap clicks where the finger is.
    case touch
    /// The whole view moves the pointer, like a laptop's trackpad.
    case trackpad
}

/// Turns touches into pointer movement, clicks, scrolling and zooming.
@MainActor
@Observable
final class PointerInput {
    private static let trackpadSpeed: CGFloat = 1.5
    /// How far two fingers move for one step of the wheel.
    private static let scrollStep: CGFloat = 16
    private static let doubleTapTime: Duration = .milliseconds(400)
    private static let doubleTapDistance: CGFloat = 24

    var mode = PointerMode.touch
    var viewport: Viewport
    /// The pointer on the computer's screen, with fractions so that slow movement adds up.
    private(set) var position: CGPoint

    @ObservationIgnored private let send: (ScreenInput) -> Void
    /// Wrap every press of a button, to hold down the modifier keys the owner picked.
    @ObservationIgnored var willPress: () -> Void = {}
    @ObservationIgnored var didRelease: () -> Void = {}

    @ObservationIgnored private var isPressing = false
    @ObservationIgnored private var lastTap: (place: CGPoint, time: ContinuousClock.Instant)?
    @ObservationIgnored private var twoFingers: TwoFingerGesture?

    init(screenSize: ScreenSize, send: @escaping (ScreenInput) -> Void) {
        viewport = Viewport(screenSize: screenSize)
        position = CGPoint(x: screenSize.width / 2, y: screenSize.height / 2)
        self.send = send
    }

    /// The pointer's place in the view.
    var marker: CGPoint { viewport.viewPoint(of: position) }

    func screenSizeChanged(to size: ScreenSize) {
        guard size != viewport.screenSize else { return }
        release()
        viewport.screenSize = size
        position = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    // MARK: One finger

    func tap(at place: CGPoint, time: ContinuousClock.Instant = .now) {
        click(.primary, at: steadied(place, time: time))
    }

    func dragBegan(at place: CGPoint) {
        guard mode == .touch else { return }
        move(to: place)
        press()
    }

    func dragMoved(to place: CGPoint, by movement: CGVector) {
        switch mode {
        case .touch: move(to: place)
        case .trackpad: move(by: movement)
        }
        sendPointer()
    }

    func dragEnded() {
        release()
    }

    /// Holding a finger still in trackpad mode grabs what is under the pointer.
    func holdBegan() {
        guard mode == .trackpad else { return }
        press()
    }

    // MARK: Two fingers

    func twoFingerTap(at place: CGPoint) {
        click(.secondary, at: place)
    }

    /// - Parameters:
    ///   - translation: The movement since the gesture began.
    ///   - scale: The change in distance between the fingers since the gesture began.
    func twoFingersMoved(at place: CGPoint, translation: CGVector, scale: CGFloat) {
        var gesture = twoFingers ?? TwoFingerGesture(start: place)
        defer { twoFingers = gesture }
        switch gesture.update(place: place, translation: translation, scale: scale) {
        case .none:
            break
        case .zoom(let factor, let movement):
            viewport.zoom(by: factor, around: place)
            viewport.pan(by: movement)
        case .scroll(let distance):
            let (horizontal, vertical) = gesture.wheelSteps(for: distance, step: Self.scrollStep)
            guard horizontal != 0 || vertical != 0 else { return }
            if mode == .touch { move(to: gesture.start) }
            send(.scroll(at: point, horizontal: horizontal, vertical: vertical))
        }
    }

    func twoFingersEnded() {
        twoFingers = nil
    }

    // MARK: Buttons

    /// Lets go of a held button, for example when a call interrupts a drag.
    func release() {
        guard isPressing else { return }
        isPressing = false
        sendPointer()
        didRelease()
    }

    private var point: ScreenPoint { viewport.pixel(at: position) }

    private func press() {
        guard !isPressing else { return }
        willPress()
        isPressing = true
        sendPointer()
    }

    private func click(_ button: PointerButtons, at place: CGPoint) {
        release()
        if mode == .touch { move(to: place) }
        send(.pointer(point, buttons: []))
        willPress()
        send(.pointer(point, buttons: button))
        send(.pointer(point, buttons: []))
        didRelease()
    }

    private func sendPointer() {
        send(.pointer(point, buttons: isPressing ? .primary : []))
    }

    private func move(to place: CGPoint) {
        let point = viewport.screenPoint(at: place)
        position = CGPoint(x: point.x, y: point.y)
    }

    private func move(by movement: CGVector) {
        guard viewport.scale > 0 else { return }
        let speed = Self.trackpadSpeed / viewport.scale
        position.x = min(max(position.x + movement.dx * speed, 0), CGFloat(viewport.screenSize.width - 1))
        position.y = min(max(position.y + movement.dy * speed, 0), CGFloat(viewport.screenSize.height - 1))
        viewport.reveal(position)
    }

    /// A finger never lands on the same spot twice, but a double click has to.
    private func steadied(_ place: CGPoint, time: ContinuousClock.Instant) -> CGPoint {
        if let lastTap, time - lastTap.time < Self.doubleTapTime,
            hypot(place.x - lastTap.place.x, place.y - lastTap.place.y) < Self.doubleTapDistance
        {
            self.lastTap?.time = time
            return lastTap.place
        }
        lastTap = (place, time)
        return place
    }
}
