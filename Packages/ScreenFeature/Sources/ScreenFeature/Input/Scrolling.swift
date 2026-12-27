import CoreGraphics
import Foundation

/// Turns movement of the fingers into steps of the wheel, and keeps going for a while after a flick.
struct Scrolling {
    /// Below this speed the page stands still, in points per second.
    private static let slowest: CGFloat = 25
    private static let fastest: CGFloat = 4000
    /// How much speed is left after a millisecond, the same as in the phone's own lists.
    private static let friction = 0.998

    /// How far one step of the wheel moves a page, in pixels of the computer.
    let pixelsPerStep: CGFloat
    private var remainder = CGVector.zero
    private var velocity = CGVector.zero

    init(pixelsPerStep: CGFloat) {
        self.pixelsPerStep = pixelsPerStep
    }

    var isGliding: Bool { velocity != .zero }

    /// The page follows the fingers, so moving them up scrolls down.
    ///
    /// - Parameter scale: Points per pixel of the computer.
    mutating func steps(for distance: CGVector, scale: CGFloat) -> (horizontal: Int, vertical: Int) {
        guard scale > 0 else { return (0, 0) }
        remainder.dx -= distance.dx / scale / pixelsPerStep
        remainder.dy -= distance.dy / scale / pixelsPerStep
        let steps = (horizontal: Int(remainder.dx), vertical: Int(remainder.dy))
        remainder.dx -= CGFloat(steps.horizontal)
        remainder.dy -= CGFloat(steps.vertical)
        return steps
    }

    /// Starts gliding with the speed the fingers had when they left the screen, in points per second.
    mutating func flick(_ velocity: CGVector) {
        let speed = hypot(velocity.dx, velocity.dy)
        guard speed > Self.slowest else { return stop() }
        let factor = min(Self.fastest / speed, 1)
        self.velocity = CGVector(dx: velocity.dx * factor, dy: velocity.dy * factor)
    }

    /// The distance the page glides in the next moment.
    mutating func glide(for seconds: TimeInterval) -> CGVector {
        let remaining = pow(Self.friction, seconds * 1000)
        // The area under the falling speed, so that the distance doesn't depend on the frame rate.
        let time = (remaining - 1) / (log(Self.friction) * 1000)
        let distance = CGVector(dx: velocity.dx * time, dy: velocity.dy * time)
        velocity.dx *= remaining
        velocity.dy *= remaining
        if hypot(velocity.dx, velocity.dy) < Self.slowest { velocity = .zero }
        return distance
    }

    mutating func stop() {
        velocity = .zero
        remainder = .zero
    }
}
