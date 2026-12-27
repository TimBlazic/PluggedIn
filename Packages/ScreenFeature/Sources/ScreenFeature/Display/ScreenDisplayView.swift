import PluggedInCore
import QuartzCore
import UIKit

/// Draws the computer's screen, at most once per refresh of the phone's display.
class ScreenDisplayView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    var frameToShow: ScreenFrame? {
        didSet { setNeedsRedraw() }
    }
    var picture: CGRect = .zero {
        didSet { if picture != oldValue { setNeedsRedraw() } }
    }

    private let renderer = FrameRenderer()
    private var displayLink: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        guard let layer = layer as? CAMetalLayer else { return }
        layer.device = renderer?.device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // The scaling filter writes to the drawable from a compute shader.
        layer.framebufferOnly = false
        layer.isOpaque = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Call this when the content of the current frame changed.
    func setNeedsRedraw() {
        displayLink?.isPaused = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(redraw))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        (layer as? CAMetalLayer)?.drawableSize = CGSize(
            width: bounds.width * scale,
            height: bounds.height * scale
        )
        setNeedsRedraw()
    }

    @objc private func redraw() {
        guard let layer = layer as? CAMetalLayer, let renderer, let frameToShow, bounds.width > 0,
            bounds.height > 0
        else {
            displayLink?.isPaused = true
            return
        }
        guard let drawable = layer.nextDrawable() else { return }
        displayLink?.isPaused = true
        let scale = layer.drawableSize.width / bounds.width
        let commands = renderer.draw(
            frameToShow,
            to: drawable.texture,
            picture: picture.applying(CGAffineTransform(scaleX: scale, y: scale))
        )
        commands?.present(drawable)
        commands?.commit()
    }
}
