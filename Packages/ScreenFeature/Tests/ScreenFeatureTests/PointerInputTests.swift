import CoreGraphics
import PluggedInCore
import Testing

@testable import ScreenFeature

@MainActor
struct PointerInputTests {
    private final class Sent {
        var inputs: [ScreenInput] = []
    }

    private let sent = Sent()
    private let pointer: PointerInput

    /// Half a point per pixel, without bars.
    init() {
        pointer = PointerInput(screenSize: ScreenSize(width: 800, height: 800)) { [sent] in
            sent.inputs.append($0)
        }
        pointer.viewport.viewSize = CGSize(width: 400, height: 400)
    }

    @Test func clicksWhereTheFingerIs() {
        pointer.tap(at: CGPoint(x: 100, y: 50))
        let point = ScreenPoint(x: 200, y: 100)
        #expect(
            sent.inputs == [
                .pointer(point, buttons: []), .pointer(point, buttons: .primary),
                .pointer(point, buttons: []),
            ]
        )
    }

    @Test func secondTapLandsOnTheFirst() {
        let start = ContinuousClock.now
        pointer.tap(at: CGPoint(x: 100, y: 50), time: start)
        pointer.tap(at: CGPoint(x: 110, y: 58), time: start + .milliseconds(200))
        #expect(sent.inputs.last == .pointer(ScreenPoint(x: 200, y: 100), buttons: []))
        pointer.tap(at: CGPoint(x: 110, y: 58), time: start + .seconds(2))
        #expect(sent.inputs.last == .pointer(ScreenPoint(x: 220, y: 116), buttons: []))
    }

    @Test func rightClicksWithTwoFingers() {
        pointer.twoFingerTap(at: CGPoint(x: 100, y: 50))
        #expect(sent.inputs.contains(.pointer(ScreenPoint(x: 200, y: 100), buttons: .secondary)))
        #expect(sent.inputs.last == .pointer(ScreenPoint(x: 200, y: 100), buttons: []))
    }

    @Test func dragsWithTheButtonDown() {
        pointer.dragBegan(at: CGPoint(x: 10, y: 10))
        pointer.dragMoved(to: CGPoint(x: 20, y: 10), by: CGVector(dx: 10, dy: 0))
        pointer.dragEnded()
        #expect(
            sent.inputs == [
                .pointer(ScreenPoint(x: 20, y: 20), buttons: .primary),
                .pointer(ScreenPoint(x: 40, y: 20), buttons: .primary),
                .pointer(ScreenPoint(x: 40, y: 20), buttons: []),
            ]
        )
    }

    @Test func trackpadMovesWithoutClicking() {
        pointer.mode = .trackpad
        pointer.dragBegan(at: .zero)
        pointer.dragMoved(to: .zero, by: CGVector(dx: 10, dy: -10))
        pointer.dragEnded()
        #expect(sent.inputs == [.pointer(ScreenPoint(x: 430, y: 370), buttons: [])])
        pointer.dragMoved(to: .zero, by: CGVector(dx: 9999, dy: -9999))
        #expect(sent.inputs.last == .pointer(ScreenPoint(x: 799, y: 0), buttons: []))
        pointer.tap(at: .zero)
        #expect(sent.inputs.contains(.pointer(ScreenPoint(x: 799, y: 0), buttons: .primary)))
    }

    @Test func theSpaceBelowThePictureIsATrackpad() {
        pointer.viewport.alignsToTop = true
        pointer.viewport.viewSize = CGSize(width: 400, height: 700)
        #expect(pointer.viewport.picture == CGRect(x: 0, y: 0, width: 400, height: 400))
        pointer.fingerLanded(at: CGPoint(x: 100, y: 405))
        #expect(pointer.mode == .touch)
        #expect(!pointer.hasUsedTrackpad)
        pointer.fingerLanded(at: CGPoint(x: 100, y: 600))
        #expect(pointer.mode == .trackpad)
        #expect(pointer.hasUsedTrackpad)
        pointer.fingerLanded(at: CGPoint(x: 100, y: 100))
        #expect(pointer.mode == .touch)
        pointer.isTrackpadOnly = true
        pointer.fingerLanded(at: CGPoint(x: 100, y: 100))
        #expect(pointer.mode == .trackpad)
    }

    @Test func aSecondFingerDoesNotChangeADrag() {
        pointer.dragBegan(at: CGPoint(x: 10, y: 10))
        pointer.fingerLanded(at: CGPoint(x: 10, y: 900))
        #expect(pointer.mode == .touch)
    }

    @Test func trackpadDragsAfterHolding() {
        pointer.mode = .trackpad
        pointer.holdBegan()
        pointer.dragMoved(to: .zero, by: CGVector(dx: 10, dy: 0))
        pointer.dragEnded()
        #expect(
            sent.inputs.suffix(2) == [
                .pointer(ScreenPoint(x: 430, y: 400), buttons: .primary),
                .pointer(ScreenPoint(x: 430, y: 400), buttons: []),
            ]
        )
    }

    @Test func zoomedPictureFollowsTheTrackpadPointer() {
        pointer.mode = .trackpad
        pointer.viewport.zoom(by: 4, around: CGPoint(x: 200, y: 200))
        for _ in 0..<60 { pointer.dragMoved(to: .zero, by: CGVector(dx: 10, dy: 10)) }
        #expect(CGRect(x: 0, y: 0, width: 400, height: 400).contains(pointer.marker))
    }

    @Test func scrollsWithTwoFingers() {
        let start = CGPoint(x: 100, y: 100)
        pointer.twoFingersMoved(at: start, translation: CGVector(dx: 0, dy: -4), scale: 1)
        #expect(sent.inputs.isEmpty)
        // Moving the fingers up shows what is below. 15 points are 30 pixels here, two steps on a Mac.
        pointer.twoFingersMoved(at: start, translation: CGVector(dx: 0, dy: -19), scale: 1.05)
        #expect(sent.inputs == [.scroll(at: ScreenPoint(x: 200, y: 200), horizontal: 0, vertical: 2)])
        // Spreading the fingers later doesn't turn it into a zoom.
        pointer.twoFingersMoved(at: start, translation: CGVector(dx: 0, dy: -19), scale: 2)
        #expect(pointer.viewport.zoom == 1)
    }

    private var scrolledSteps: Int {
        sent.inputs.reduce(0) { if case .scroll(_, _, let steps) = $1 { $0 + steps } else { $0 } }
    }

    private func flick() {
        for distance in [-4.0, -20] {
            pointer.twoFingersMoved(
                at: CGPoint(x: 100, y: 100),
                translation: CGVector(dx: 0, dy: distance),
                scale: 1
            )
        }
        pointer.twoFingersEnded(velocity: CGVector(dx: 0, dy: -1000))
    }

    @Test(arguments: [60.0, 120]) func aFlickedPageSlowsDownAndStops(framesPerSecond: Double) {
        flick()
        let before = scrolledSteps
        var frames = 0.0
        while pointer.isGliding, frames < 10_000 {
            pointer.glide(for: 1 / framesPerSecond)
            frames += 1
        }
        // About 490 points, the same at every frame rate.
        #expect((63...67).contains(scrolledSteps - before))
        #expect((1...3).contains(frames / framesPerSecond))
    }

    @Test func aTouchStopsAFlickedPage() {
        flick()
        #expect(pointer.isGliding)
        pointer.fingerLanded(at: CGPoint(x: 100, y: 100))
        #expect(!pointer.isGliding)
    }

    @Test func aZoomDoesNotGlide() {
        for scale in [1.2, 2] {
            pointer.twoFingersMoved(at: CGPoint(x: 200, y: 200), translation: .zero, scale: scale)
        }
        pointer.twoFingersEnded(velocity: CGVector(dx: 0, dy: -1000))
        #expect(!pointer.isGliding)
    }

    @Test func zoomsWithoutSendingAnything() {
        pointer.twoFingersMoved(at: CGPoint(x: 200, y: 200), translation: .zero, scale: 1.2)
        pointer.twoFingersMoved(at: CGPoint(x: 200, y: 200), translation: .zero, scale: 2)
        pointer.twoFingersEnded()
        #expect(abs(pointer.viewport.zoom - 2) < 0.001)
        #expect(sent.inputs.isEmpty)
    }

    @Test func holdsPickedModifiersAroundAClick() {
        let keyboard = KeyboardInput(platform: .windows) { [sent] in sent.inputs.append($0) }
        pointer.willPress = { keyboard.pressPicked() }
        pointer.didRelease = { keyboard.releasePicked() }
        keyboard.toggle(.control)
        pointer.tap(at: .zero)
        #expect(sent.inputs[1] == .key(.control, isDown: true))
        #expect(sent.inputs.last == .key(.control, isDown: false))
        #expect(keyboard.picked.isEmpty)
    }

    @Test func letsGoWhenTheScreenSizeChanges() {
        pointer.dragBegan(at: .zero)
        pointer.screenSizeChanged(to: ScreenSize(width: 100, height: 100))
        #expect(sent.inputs.last == .pointer(ScreenPoint(x: 0, y: 0), buttons: []))
    }
}
