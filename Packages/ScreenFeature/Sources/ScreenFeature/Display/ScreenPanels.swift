import CoreGraphics

/// The canvas handles gestures across both panels. Only the first panel displays remote pixels.
struct ScreenPanels {
    let display: CGSize
    private let size: CGSize

    init(size: CGSize, fold: CGRect?) {
        self.size = size
        var display = size
        if let fold, fold.intersects(CGRect(origin: .zero, size: size)) {
            if fold.height > fold.width, fold.minX > 0 {
                display.width = fold.minX
            } else if fold.width > fold.height, fold.minY > 0 {
                display.height = fold.minY
            }
        }
        self.display = display
    }

    func trackpad(below picture: CGRect, alignsToTop: Bool) -> CGRect {
        if display.width < size.width {
            return CGRect(x: display.width, y: 0, width: size.width - display.width, height: size.height)
        }
        let top = alignsToTop ? min(picture.maxY, display.height) : display.height
        return CGRect(x: 0, y: top, width: size.width, height: size.height - top)
    }
}
