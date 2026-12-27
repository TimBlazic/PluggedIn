import SwiftUI
import Testing
import UIKit

@testable import DesignSystem

struct ContrastTests {
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func smallTextIsReadable(style: UIUserInterfaceStyle) {
        #expect(contrast(.quietText, .page, style) >= 4.5)
        #expect(contrast(.quietText, .quietFill, style) >= 4.5)
        #expect(contrast(.cardText, .quietFill, style) >= 4.5)
        #expect(contrast(.destructive, .page, style) >= 4.5)
        #expect(contrast(.onInk, .ink, style) >= 4.5)
        #expect(contrast(.summaryText, .page, style) >= 3)
    }

    private func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> Double {
        let values = [a, b].map { luminance($0, style) }.sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    private func luminance(_ color: Color, _ style: UIUserInterfaceStyle) -> Double {
        var (r, g, b, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&r, green: &g, blue: &b, alpha: &alpha)
        let linear = [r, g, b].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
