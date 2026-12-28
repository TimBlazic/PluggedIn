import Testing
import UIKit

@testable import ManageFeature

@MainActor
struct ZoomingScrollViewTests {
    @Test func keepsTheZoomAndFocusWhenTheWindowResizes() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200)).image { _ in }
        let view = ZoomingScrollView(image: try #require(image.cgImage), label: "Preview")
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        view.layoutIfNeeded()
        view.zoomScale = 3
        view.contentOffset = CGPoint(x: 280, y: 420)
        view.layoutIfNeeded()

        view.frame.size = CGSize(width: 800, height: 500)
        view.layoutIfNeeded()
        #expect(view.zoomScale == 3)
        #expect(abs(view.bounds.midX / view.contentSize.width - 0.4) < 0.001)
        #expect(abs(view.bounds.midY / view.contentSize.height - 0.6) < 0.001)

        view.frame.size = CGSize(width: 400, height: 600)
        view.layoutIfNeeded()
        #expect(abs(view.contentOffset.x - 280) < 1)
        #expect(abs(view.contentOffset.y - 420) < 1)
    }
}
