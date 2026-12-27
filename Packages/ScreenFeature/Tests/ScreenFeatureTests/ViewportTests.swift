import CoreGraphics
import PluggedInCore
import Testing

@testable import ScreenFeature

struct ViewportTests {
    /// A wide screen on an upright phone: 0.25 points per pixel, with bars of 275 points above and below.
    private let wide = Viewport(
        viewSize: CGSize(width: 400, height: 800),
        screenSize: ScreenSize(width: 1600, height: 1000)
    )

    @Test func centersThePictureBetweenBars() {
        #expect(wide.picture == CGRect(x: 0, y: 275, width: 400, height: 250))
    }

    @Test func convertsTouchesInALetterboxedPicture() {
        #expect(wide.screenPoint(at: CGPoint(x: 0, y: 275)) == ScreenPoint(x: 0, y: 0))
        #expect(wide.screenPoint(at: CGPoint(x: 200, y: 400)) == ScreenPoint(x: 800, y: 500))
        #expect(wide.screenPoint(at: CGPoint(x: 399.9, y: 524.9)) == ScreenPoint(x: 1599, y: 999))
    }

    @Test func movesTouchesOnTheBarsToTheClosestEdge() {
        #expect(wide.screenPoint(at: CGPoint(x: 200, y: 10)) == ScreenPoint(x: 800, y: 0))
        #expect(wide.screenPoint(at: CGPoint(x: 900, y: 900)) == ScreenPoint(x: 1599, y: 999))
        #expect(wide.screenPoint(at: CGPoint(x: -50, y: 400)) == ScreenPoint(x: 0, y: 500))
    }

    @Test func putsBarsAtTheSidesOfATallScreen() {
        let tall = Viewport(
            viewSize: CGSize(width: 800, height: 400),
            screenSize: ScreenSize(width: 1000, height: 1000)
        )
        #expect(tall.picture == CGRect(x: 200, y: 0, width: 400, height: 400))
        #expect(tall.screenPoint(at: CGPoint(x: 300, y: 200)) == ScreenPoint(x: 250, y: 500))
    }

    @Test(arguments: [
        CGPoint(x: 0, y: 275), CGPoint(x: 123, y: 456), CGPoint(x: 399, y: 524),
    ])
    func keepsTheSpotUnderTheFingersWhileZooming(_ anchor: CGPoint) {
        var viewport = wide
        viewport.zoom(by: 4, around: CGPoint(x: 200, y: 400))
        let before = viewport.screenPoint(at: anchor)
        viewport.zoom(by: 1.5, around: anchor)
        let after = viewport.screenPoint(at: anchor)
        #expect(abs(after.x - before.x) <= 1)
        #expect(abs(after.y - before.y) <= 1)
    }

    @Test func convertsBothWaysWhenZoomedAndMoved() {
        var viewport = wide
        viewport.zoom(by: 5, around: CGPoint(x: 130, y: 380))
        viewport.pan(by: CGVector(dx: -90, dy: 55))
        for x in stride(from: 0, to: 1600, by: 177) {
            let position = CGPoint(x: Double(x) + 0.5, y: 500.5)
            #expect(viewport.screenPoint(at: viewport.viewPoint(of: position)) == ScreenPoint(x: x, y: 500))
        }
    }

    @Test func neverLeavesAGapWhenMoved() {
        var viewport = wide
        viewport.zoom(by: 8, around: .zero)
        viewport.pan(by: CGVector(dx: 10_000, dy: 10_000))
        #expect(viewport.picture.origin == .zero)
        viewport.pan(by: CGVector(dx: -10_000, dy: -10_000))
        #expect(viewport.picture.maxX == 400)
        #expect(viewport.picture.maxY == 800)
    }

    @Test func limitsZoom() {
        var viewport = wide
        viewport.zoom(by: 0.1, around: .zero)
        #expect(viewport.zoom == 1)
        viewport.zoom(by: 1000, around: .zero)
        #expect(viewport.scale == 3)
        for factor in [0, -1, CGFloat.nan, .infinity] { viewport.zoom(by: factor, around: .zero) }
        #expect(viewport.scale == 3)
    }

    @Test func keepsSizeAndCenterWhenTheKeyboardAppears() {
        var viewport = wide
        viewport.zoom(by: 6, around: CGPoint(x: 200, y: 400))
        let scale = viewport.scale
        let center = viewport.screenPoint(at: CGPoint(x: 200, y: 400))
        viewport.viewSize.height = 450
        #expect(abs(viewport.scale - scale) < 0.0001)
        let newCenter = viewport.screenPoint(at: CGPoint(x: 200, y: 225))
        #expect(abs(newCenter.x - center.x) <= 1)
        #expect(abs(newCenter.y - center.y) <= 1)
    }

    @Test func fitsANewScreenSize() {
        var viewport = wide
        viewport.zoom(by: 4, around: .zero)
        viewport.screenSize = ScreenSize(width: 800, height: 1600)
        #expect(viewport.picture == CGRect(x: 0, y: 0, width: 400, height: 800))
    }

    @Test func survivesAViewWithoutASize() {
        var viewport = Viewport(screenSize: ScreenSize(width: 10, height: 10))
        viewport.zoom(by: 2, around: .zero)
        #expect(viewport.screenPoint(at: CGPoint(x: 5, y: 5)) == ScreenPoint(x: 0, y: 0))
        viewport.viewSize = CGSize(width: 100, height: 100)
        #expect(viewport.picture.size == CGSize(width: 100, height: 100))
    }
}
