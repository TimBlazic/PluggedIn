import CoreGraphics
import PluggedInCore

/// Where the computer's picture sits inside the view, and how the two sets of coordinates convert.
struct Viewport: Equatable {
    /// How large a single pixel of the computer can get, in points.
    private static let maximumScale: CGFloat = 3

    var viewSize: CGSize = .zero {
        didSet { keepCenter(from: oldValue) }
    }
    var screenSize: ScreenSize {
        didSet { if screenSize != oldValue { fit() } }
    }
    /// Leaves all the empty space below the picture, where the trackpad is.
    var alignsToTop = false {
        didSet { if alignsToTop != oldValue { settle() } }
    }
    /// 1 shows the whole picture.
    private(set) var zoom: CGFloat = 1
    /// The picture's top left corner in the view.
    private(set) var origin: CGPoint = .zero

    init(viewSize: CGSize = .zero, screenSize: ScreenSize) {
        self.viewSize = viewSize
        self.screenSize = screenSize
        fit()
    }

    /// Points per pixel of the computer.
    var scale: CGFloat { fittingScale * zoom }

    /// The picture's place in the view, which can reach past the view's edges.
    var picture: CGRect {
        CGRect(
            x: origin.x,
            y: origin.y,
            width: CGFloat(screenSize.width) * scale,
            height: CGFloat(screenSize.height) * scale
        )
    }

    mutating func fit() {
        zoom = 1
        origin = .zero
        settle()
    }

    /// Zooms so that the spot under `anchor` stays where it is.
    mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        guard factor.isFinite, factor > 0, fittingScale > 0 else { return }
        let oldZoom = zoom
        zoom = min(max(zoom * factor, 1), max(Self.maximumScale / fittingScale, 1))
        let change = zoom / oldZoom
        origin.x = anchor.x - (anchor.x - origin.x) * change
        origin.y = anchor.y - (anchor.y - origin.y) * change
        settle()
    }

    mutating func pan(by translation: CGVector) {
        origin.x += translation.dx
        origin.y += translation.dy
        settle()
    }

    /// Moves the picture just enough to show a spot of the computer's screen.
    mutating func reveal(_ position: CGPoint) {
        let spot = viewPoint(of: position)
        let margin = min(48, viewSize.width / 4, viewSize.height / 4)
        pan(
            by: CGVector(
                dx: max(margin - spot.x, 0) - max(spot.x - (viewSize.width - margin), 0),
                dy: max(margin - spot.y, 0) - max(spot.y - (viewSize.height - margin), 0)
            )
        )
    }

    /// The pixel under a place in the view, or the closest one if the place is beside the picture.
    func screenPoint(at place: CGPoint) -> ScreenPoint {
        guard scale > 0 else { return ScreenPoint(x: 0, y: 0) }
        return pixel(at: CGPoint(x: (place.x - origin.x) / scale, y: (place.y - origin.y) / scale))
    }

    /// The pixel that holds an exact position on the computer's screen.
    func pixel(at position: CGPoint) -> ScreenPoint {
        ScreenPoint(
            x: Int(min(max(position.x, 0), CGFloat(screenSize.width - 1))),
            y: Int(min(max(position.y, 0), CGFloat(screenSize.height - 1)))
        )
    }

    func viewPoint(of position: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + position.x * scale, y: origin.y + position.y * scale)
    }

    private var fittingScale: CGFloat {
        guard screenSize.width > 0, screenSize.height > 0 else { return 0 }
        return min(
            viewSize.width / CGFloat(screenSize.width),
            viewSize.height / CGFloat(screenSize.height)
        )
    }

    private mutating func keepCenter(from oldSize: CGSize) {
        guard viewSize != oldSize else { return }
        let old = Viewport(size: oldSize, copying: self)
        guard old.scale > 0, zoom > 1 else { return fit() }
        // The keyboard changes the view's size, which shouldn't change how large things look.
        let center = CGPoint(
            x: (oldSize.width / 2 - origin.x) / old.scale,
            y: (oldSize.height / 2 - origin.y) / old.scale
        )
        zoom = fittingScale > 0 ? max(old.scale / fittingScale, 1) : 1
        origin.x = viewSize.width / 2 - center.x * scale
        origin.y = viewSize.height / 2 - center.y * scale
        settle()
    }

    private init(size: CGSize, copying other: Viewport) {
        viewSize = size
        screenSize = other.screenSize
        zoom = other.zoom
        origin = other.origin
        alignsToTop = other.alignsToTop
    }

    /// Centers a picture that is smaller than the view and keeps a larger one from leaving a gap.
    private mutating func settle() {
        origin.x = Self.settled(origin.x, length: CGFloat(screenSize.width) * scale, in: viewSize.width)
        let height = CGFloat(screenSize.height) * scale
        origin.y =
            alignsToTop && height <= viewSize.height
            ? 0 : Self.settled(origin.y, length: height, in: viewSize.height)
    }

    private static func settled(_ origin: CGFloat, length: CGFloat, in space: CGFloat) -> CGFloat {
        length <= space ? (space - length) / 2 : min(max(origin, space - length), 0)
    }
}
