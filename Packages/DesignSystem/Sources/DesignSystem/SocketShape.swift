import SwiftUI

/// The logo as a shape, so it stays sharp at any size: a round socket with two slots.
public struct SocketShape: Shape {
    /// The size of the disc, from 0 to 1.
    public var scale: Double
    /// How far the slots have turned, from upright at 0 to 1.
    public var turn: Double
    /// Enlarges everything around the middle of the upper left slot.
    public var zoom: Double

    public init(scale: Double = 1, turn: Double = 1, zoom: Double = 1) {
        self.scale = scale
        self.turn = turn
        self.zoom = zoom
    }

    /// Distances are parts of the disc's diameter.
    private static let slotDistance = 76.0 / 600
    private static let slotWidth = 76.0 / 600
    private static let slotHeight = 240.0 / 600

    public var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(scale, AnimatablePair(turn, zoom)) }
        set {
            scale = newValue.first
            turn = newValue.second.first
            zoom = newValue.second.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let diameter = min(rect.width, rect.height)
        var path = Path(ellipseIn: CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
        for side in [-1.0, 1] {
            let slot = CGRect(
                x: side * Self.slotDistance - Self.slotWidth / 2,
                y: -Self.slotHeight / 2,
                width: Self.slotWidth,
                height: Self.slotHeight
            )
            path.addPath(
                Path(roundedRect: slot, cornerRadius: Self.slotWidth / 2, style: .circular),
                transform: CGAffineTransform(rotationAngle: turn * .pi / 4)
            )
        }
        let slotOffset = -Self.slotDistance * 0.5.squareRoot()
        return path.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: diameter * scale, y: diameter * scale)
                .translatedBy(x: slotOffset, y: slotOffset)
                .scaledBy(x: zoom, y: zoom)
                .translatedBy(x: -slotOffset, y: -slotOffset)
        )
    }

    /// How much to enlarge the socket until the slot covers the whole screen.
    public static func zoom(toFill screen: CGSize, diameter: CGFloat) -> Double {
        max(76, 0.8 * (screen.width + screen.height) / (slotWidth / 2 * diameter))
    }
}
