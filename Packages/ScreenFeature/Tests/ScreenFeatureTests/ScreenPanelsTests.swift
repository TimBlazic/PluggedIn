import CoreGraphics
import PluggedInCore
import Testing

@testable import ScreenFeature

struct ScreenPanelsTests {
    private let size = CGSize(width: 840, height: 520)

    @Test func trackpadNeverCoversTheUnfoldedDesktop() {
        let panels = ScreenPanels(size: size, fold: nil)
        #expect(panels.display == size)
        let picture = CGRect(x: 0, y: 0, width: 840, height: 520)
        #expect(panels.trackpad(below: picture, alignsToTop: true).isEmpty)
        let short = CGRect(x: 0, y: 0, width: 840, height: 400)
        #expect(panels.trackpad(below: short, alignsToTop: true).height == 120)
        #expect(panels.trackpad(below: short, alignsToTop: false).isEmpty)
    }

    @Test func bookKeepsTheDesktopOnTheLeftEvenWhenZoomed() {
        let panels = ScreenPanels(size: size, fold: CGRect(x: 450, y: 0, width: 40, height: 520))
        #expect(panels.display == CGSize(width: 450, height: 520))
        let zoomed = CGRect(x: -125, y: 0, width: 1100, height: 800)
        let pad = panels.trackpad(below: zoomed, alignsToTop: false)
        #expect(pad.minX == panels.display.width)
        #expect(pad.maxX == size.width)
    }

    @Test func tabletopKeepsTheDesktopAboveTheFold() {
        let panels = ScreenPanels(size: size, fold: CGRect(x: 0, y: 270, width: 840, height: 36))
        #expect(panels.display == CGSize(width: 840, height: 270))
        let pad = panels.trackpad(below: .zero, alignsToTop: false)
        #expect(pad.minY == panels.display.height)
        #expect(pad.maxY == size.height)
    }

    @MainActor
    @Test func touchingTheOtherPanelMovesThePointerInsteadOfDraggingTheDesktop() {
        let pointer = PointerInput(screenSize: ScreenSize(width: 1600, height: 1000)) { _ in }
        pointer.viewport.viewSize = CGSize(width: 400, height: 300)
        pointer.viewport.zoom(by: 4, around: .zero)
        pointer.fingerLanded(at: CGPoint(x: 600, y: 150))
        #expect(pointer.mode == .trackpad)
        pointer.fingerLanded(at: CGPoint(x: 200, y: 400))
        #expect(pointer.mode == .trackpad)
        pointer.fingerLanded(at: CGPoint(x: 200, y: 150))
        #expect(pointer.mode == .touch)
    }
}
