import CoreGraphics

/// Decides whether two fingers scroll or zoom. It settles on one, so a scroll never turns into a zoom.
struct TwoFingerGesture {
    enum Action: Equatable {
        case none
        case scroll(CGVector)
        case zoom(factor: CGFloat, movement: CGVector)
    }

    private enum Kind {
        case undecided
        case scrolling
        case zooming
    }

    private static let zoomThreshold: CGFloat = 0.12
    private static let scrollThreshold: CGFloat = 10

    let start: CGPoint
    private var kind = Kind.undecided
    private var lastPlace: CGPoint
    private var lastTranslation = CGVector.zero
    private var lastScale: CGFloat = 1

    var isScrolling: Bool { kind == .scrolling }

    init(start: CGPoint) {
        self.start = start
        lastPlace = start
    }

    mutating func update(place: CGPoint, translation: CGVector, scale: CGFloat) -> Action {
        if kind == .undecided {
            if abs(scale - 1) > Self.zoomThreshold {
                kind = .zooming
            } else if hypot(translation.dx, translation.dy) > Self.scrollThreshold {
                kind = .scrolling
            } else {
                return .none
            }
        }
        defer {
            lastPlace = place
            lastTranslation = translation
            lastScale = scale
        }
        if kind == .scrolling {
            return .scroll(
                CGVector(dx: translation.dx - lastTranslation.dx, dy: translation.dy - lastTranslation.dy)
            )
        }
        return .zoom(
            factor: scale / lastScale,
            movement: CGVector(dx: place.x - lastPlace.x, dy: place.y - lastPlace.y)
        )
    }
}
