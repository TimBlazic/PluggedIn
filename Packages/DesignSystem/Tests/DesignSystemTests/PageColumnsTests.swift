import CoreGraphics
import Testing

@testable import DesignSystem

struct PageColumnsTests {
    @Test func leavesSpaceForAnOffCenterFold() throws {
        let fold = CGRect(x: 440, y: 0, width: 40, height: 600)
        let pair = try #require(PageColumns(width: 840, fold: fold, minimumWidth: 330, spacing: 16))
        #expect(pair.leading == 432)
        #expect(pair.leading + pair.spacing == 488)
        #expect(PageColumns(width: 840, fold: fold, minimumWidth: 360, spacing: 16) == nil)
    }

    @Test func onlySplitsWhenBothColumnsFit() {
        #expect(PageColumns(width: 420, fold: nil, minimumWidth: 320, spacing: 20) == nil)
        #expect(PageColumns(width: 660, fold: nil, minimumWidth: 320, spacing: 20)?.leading == 320)
    }
}
