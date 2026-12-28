import SwiftUI
import UIKit

/// A picture that fills the space it has. Pinch or double tap to look closer.
struct ZoomableImage: UIViewRepresentable {
    let image: CGImage
    let label: String
    @Binding var isZoomed: Bool

    func makeUIView(context: Context) -> ZoomingScrollView {
        let view = ZoomingScrollView(image: image, label: label)
        view.onZoom = { isZoomed = $0 }
        return view
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {}
}

final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    var onZoom: (Bool) -> Void = { _ in }

    private static let doubleTapScale: CGFloat = 3
    private let picture: UIImageView
    private let pixels: CGSize
    private var laidOutSize = CGSize.zero

    init(image: CGImage, label: String) {
        pixels = CGSize(width: image.width, height: image.height)
        picture = UIImageView(image: UIImage(cgImage: image))
        super.init(frame: .zero)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = label
        addSubview(picture)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOutSize, bounds.width > 0, bounds.height > 0 {
            let zoom = zoomScale
            let focus = CGPoint(
                x: (contentOffset.x + laidOutSize.width / 2) / max(contentSize.width, 1),
                y: (contentOffset.y + laidOutSize.height / 2) / max(contentSize.height, 1)
            )
            laidOutSize = bounds.size
            fit()
            if zoom > 1 {
                zoomScale = min(zoom, maximumZoomScale)
                center()
                contentOffset = CGPoint(
                    x: offset(focus.x, length: contentSize.width, in: bounds.width),
                    y: offset(focus.y, length: contentSize.height, in: bounds.height)
                )
            }
        }
        center()
    }

    /// Keep the same point in the picture centered, up to the nearest edge.
    private func offset(_ fraction: CGFloat, length: CGFloat, in space: CGFloat) -> CGFloat {
        guard length > space else { return (length - space) / 2 }
        return min(max(fraction * length - space / 2, 0), length - space)
    }

    private func fit() {
        zoomScale = 1
        let scale = min(bounds.width / pixels.width, bounds.height / pixels.height)
        picture.frame = CGRect(x: 0, y: 0, width: pixels.width * scale, height: pixels.height * scale)
        contentSize = picture.frame.size
        // Large pictures can be enlarged until one of their pixels takes two points.
        maximumZoomScale = max(4, 2 / scale)
    }

    /// Keeps the picture in the middle while it is smaller than the screen.
    private func center() {
        contentInset = UIEdgeInsets(
            top: max(0, (bounds.height - contentSize.height) / 2),
            left: max(0, (bounds.width - contentSize.width) / 2),
            bottom: 0,
            right: 0
        )
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        onZoom(scale > 1.01)
    }

    @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
        guard zoomScale < 1.01 else { return setZoomScale(1, animated: true) }
        let middle = tap.location(in: picture)
        let size = CGSize(
            width: bounds.width / Self.doubleTapScale,
            height: bounds.height / Self.doubleTapScale
        )
        zoom(
            to: CGRect(
                origin: CGPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2),
                size: size
            ),
            animated: true
        )
    }
}
