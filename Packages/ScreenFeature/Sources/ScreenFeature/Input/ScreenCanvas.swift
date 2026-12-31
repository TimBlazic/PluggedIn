import DesignSystem
import PluggedInCore
import SwiftUI
import UIKit

/// The computer's screen, with touches and keys passed on to it.
struct ScreenCanvas: UIViewRepresentable {
    let model: ScreenControls
    var isKeyboardShown: Bool
    let rotation: ScreenRotation

    func makeUIView(context: Context) -> ScreenCanvasView {
        let canvas = ScreenCanvasView(controls: model)
        rotation.canvas = canvas
        return canvas
    }

    func updateUIView(_ view: ScreenCanvasView, context: Context) {
        view.isKeyboardShown = isKeyboardShown
    }

    static func dismantleUIView(_ view: ScreenCanvasView, coordinator: ()) {
        view.letGo()
    }
}

/// Rotation requests belong to the window showing this connection.
@MainActor
final class ScreenRotation {
    weak var canvas: ScreenCanvasView?
    private var requestedLandscape = false

    func turnSideways() {
        requestedLandscape = true
        canvas?.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
    }

    func turnUpright() {
        requestedLandscape = false
        canvas?.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
    }

    func restoreIfNeeded() {
        if requestedLandscape { turnUpright() }
    }
}

final class ScreenCanvasView: ScreenDisplayView, UIKeyInput, UIGestureRecognizerDelegate {
    private let controls: ScreenControls
    private var pointer: PointerInput { controls.pointer }
    private var keyboard: KeyboardInput { controls.keyboard }

    /// Covers any part of a zoomed picture that extends onto the trackpad.
    private let trackpad = UIView()
    private let hint = UILabel()
    private var panels = ScreenPanels(size: .zero, fold: nil)
    private let marker = UIImageView(image: UIImage(systemName: "cursorarrow"))
    private let drag = UIPanGestureRecognizer()
    private let twoFingerPan = UIPanGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()
    private let swipe = UIPanGestureRecognizer()
    /// A swipe acts once, however far the fingers go on.
    private var hasSwiped = false
    private var glideTimer: CADisplayLink?
    private static let swipeDistance: CGFloat = 45
    /// Where the finger landed. A drag is recognized only after the finger moved.
    private var dragStart = CGPoint.zero
    private var lastHoldPlace: CGPoint?
    private var blockedSwipes: [UIGestureRecognizer] = []

    /// The canvas always listens for a hardware keyboard, so without the phone's keyboard it asks for an
    /// empty one.
    var isKeyboardShown = false {
        didSet {
            guard isKeyboardShown != oldValue else { return }
            setNeedsUpdateProperties()
            reloadInputViews()
            becomeFirstResponder()
        }
    }

    init(controls: ScreenControls) {
        self.controls = controls
        super.init(frame: .zero)
        controls.onNewContent = { [weak self] in self?.setNeedsRedraw() }

        trackpad.backgroundColor = UIColor(Color.page)
        trackpad.isUserInteractionEnabled = false
        hint.text = "Slide here to move the pointer"
        hint.textColor = UIColor(Color.quietText)
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.adjustsFontForContentSizeCategory = true
        hint.textAlignment = .center
        hint.numberOfLines = 0
        trackpad.addSubview(hint)

        marker.tintColor = .white
        marker.layer.shadowColor = UIColor.black.cgColor
        marker.layer.shadowOpacity = 1
        marker.layer.shadowRadius = 1
        marker.layer.shadowOffset = .zero
        marker.layer.anchorPoint = .zero
        addSubview(marker)
        addSubview(trackpad)
        addGestures()

        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityLabel = "Computer's screen"
    }

    override func updateProperties() {
        super.updateProperties()
        frameToShow = controls.frame
        picture = pointer.viewport.picture
        marker.isHidden = pointer.mode == .touch
        marker.layer.position = pointer.marker
        let pad = panels.trackpad(below: picture, alignsToTop: pointer.viewport.alignsToTop)
        trackpad.frame = pad
        let available = trackpad.bounds.insetBy(dx: 16, dy: 16)
        hint.isHidden =
            isKeyboardShown || pointer.hasUsedTrackpad || available.isEmpty
            || hint.sizeThatFits(available.size).height > available.height
        if !hint.isHidden { hint.frame = available }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var fold: CGRect?
        #if compiler(>=6.4)
            if #available(iOS 27.1, *) { fold = reservedRegions(kind: .division).first?.frame }
        #endif
        panels = ScreenPanels(size: bounds.size, fold: fold)
        let atTop = panels.display == bounds.size && traitCollection.verticalSizeClass != .compact
        if pointer.viewport.viewSize != panels.display { pointer.viewport.viewSize = panels.display }
        if pointer.viewport.alignsToTop != atTop { pointer.viewport.alignsToTop = atTop }
        setNeedsUpdateProperties()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { becomeFirstResponder() }
        blockBackSwipe(window != nil)
    }

    /// Swiping across the computer's screen must not close it. The back button still does.
    private func blockBackSwipe(_ isBlocked: Bool) {
        if isBlocked, blockedSwipes.isEmpty {
            let controller = sequence(first: self as UIResponder, next: \.next)
                .lazy.compactMap { $0 as? UINavigationController }.first
            let swipes = [
                controller?.interactivePopGestureRecognizer,
                controller?.interactiveContentPopGestureRecognizer,
            ]
            blockedSwipes = swipes.compactMap(\.self).filter(\.isEnabled)
        }
        for swipe in blockedSwipes { swipe.isEnabled = !isBlocked }
        if !isBlocked { blockedSwipes = [] }
    }

    func letGo() {
        stopGliding()
        pointer.release()
        keyboard.releaseAll()
    }

    // MARK: Keyboard

    /// iOS would take swipes with three fingers for undo, copy and paste.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
    override var canBecomeFirstResponder: Bool { true }
    override var inputView: UIView? { isKeyboardShown ? nil : UIView() }

    override func resignFirstResponder() -> Bool {
        keyboard.releaseAll()
        return super.resignFirstResponder()
    }

    let hasText = true
    // The computer has its own corrections, and the phone's would rewrite commands and passwords.
    var autocorrectionType = UITextAutocorrectionType.no
    var autocapitalizationType = UITextAutocapitalizationType.none
    var spellCheckingType = UITextSpellCheckingType.no
    var smartQuotesType = UITextSmartQuotesType.no
    var smartDashesType = UITextSmartDashesType.no
    var smartInsertDeleteType = UITextSmartInsertDeleteType.no
    var inlinePredictionType = UITextInlinePredictionType.no
    var keyboardAppearance = UIKeyboardAppearance.dark

    func insertText(_ text: String) { keyboard.type(text) }
    func deleteBackward() { keyboard.tap(.backspace) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for key in presses.compactMap(\.key) { keyboard.press(HardwareKey(key)) }
        let others = presses.filter { $0.key == nil }
        if !others.isEmpty { super.pressesBegan(others, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for key in presses.compactMap(\.key) { keyboard.release(key.keyCode) }
        let others = presses.filter { $0.key == nil }
        if !others.isEmpty { super.pressesEnded(others, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keyboard.releaseAll()
        super.pressesCancelled(presses, with: event)
    }

    // MARK: Gestures

    private func addGestures() {
        isMultipleTouchEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwoFingers))
        twoFingerTap.numberOfTouchesRequired = 2

        drag.addTarget(self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.35

        twoFingerPan.addTarget(self, action: #selector(movedTwoFingers))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        pinch.addTarget(self, action: #selector(movedTwoFingers))

        swipe.addTarget(self, action: #selector(swipedWithThreeFingers))
        swipe.minimumNumberOfTouches = 3

        for gesture in [tap, twoFingerTap, drag, hold, twoFingerPan, pinch, swipe] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        becomeFirstResponder()
        pointer.tap(at: gesture.location(in: self))
    }

    @objc private func tappedWithTwoFingers(_ gesture: UITapGestureRecognizer) {
        pointer.twoFingerTap(at: gesture.location(in: self))
    }

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        let place = gesture.location(in: self)
        let movement = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        switch gesture.state {
        case .began:
            pointer.dragBegan(at: dragStart)
            pointer.dragMoved(to: place, by: CGVector(dx: place.x - dragStart.x, dy: place.y - dragStart.y))
        case .changed:
            pointer.dragMoved(to: place, by: CGVector(dx: movement.x, dy: movement.y))
        case .ended, .cancelled, .failed:
            pointer.dragEnded()
        default: break
        }
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        let place = gesture.location(in: self)
        switch gesture.state {
        case .began:
            pointer.holdBegan()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .changed:
            if let last = lastHoldPlace {
                pointer.dragMoved(to: place, by: CGVector(dx: place.x - last.x, dy: place.y - last.y))
            }
        case .ended, .cancelled, .failed:
            pointer.dragEnded()
            lastHoldPlace = nil
            return
        default: return
        }
        lastHoldPlace = place
    }

    @objc private func movedTwoFingers(_ gesture: UIGestureRecognizer) {
        let isActive = [twoFingerPan, pinch].contains { $0.state == .began || $0.state == .changed }
        guard isActive else {
            let velocity = twoFingerPan.state == .ended ? twoFingerPan.velocity(in: self) : .zero
            pointer.twoFingersEnded(velocity: CGVector(dx: velocity.x, dy: velocity.y))
            return startGliding()
        }
        // When one finger lifts first, the middle jumps to the other finger.
        guard gesture.numberOfTouches == 2 else { return }
        let translation = twoFingerPan.translation(in: self)
        pointer.twoFingersMoved(
            at: gesture.location(in: self),
            translation: CGVector(dx: translation.x, dy: translation.y),
            scale: pinch.state == .began || pinch.state == .changed ? pinch.scale : 1
        )
    }

    @objc private func swipedWithThreeFingers(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            // Turning them off and on again ends what the first two fingers had started.
            for other in [twoFingerPan, pinch] {
                other.isEnabled = false
                other.isEnabled = true
            }
        }
        guard gesture.state == .began || gesture.state == .changed else {
            hasSwiped = false
            return
        }
        let movement = gesture.translation(in: self)
        guard !hasSwiped, hypot(movement.x, movement.y) > Self.swipeDistance else { return }
        hasSwiped = true
        controls.perform(controls.desktop.shortcut(forSwipe: CGVector(dx: movement.x, dy: movement.y)))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: Gliding

    private func startGliding() {
        guard pointer.isGliding, glideTimer == nil else { return }
        let timer = CADisplayLink(target: self, selector: #selector(glide))
        timer.add(to: .main, forMode: .common)
        glideTimer = timer
    }

    @objc private func glide(_ timer: CADisplayLink) {
        pointer.glide(for: timer.targetTimestamp - timer.timestamp)
        if !pointer.isGliding { stopGliding() }
    }

    private func stopGliding() {
        pointer.stopGliding()
        // The timer keeps the view alive for as long as it runs.
        glideTimer?.invalidate()
        glideTimer = nil
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture is UILongPressGestureRecognizer ? pointer.mode == .trackpad : true
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gesture === drag, drag.numberOfTouches == 0 {
            dragStart = touch.location(in: self)
            pointer.fingerLanded(at: dragStart)
        }
        return true
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        let pair: Set = [gesture, other]
        // Three fingers rarely land together, so the first two may have started something already.
        return pair.isSubset(of: [twoFingerPan, pinch, swipe])
    }
}
