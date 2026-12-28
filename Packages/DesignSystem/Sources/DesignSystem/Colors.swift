import SwiftUI

/// Every color the interface uses. `docs/design.md` explains when to use which.
extension ShapeStyle where Self == Color {
    public static var page: Color { .adaptive(light: 0xFFFFFF, dark: 0x000000) }
    public static var ink: Color { .adaptive(light: 0x000000, dark: 0xFFFFFF) }
    public static var onInk: Color { .adaptive(light: 0xFFFFFF, dark: 0x000000) }
    public static var quietFill: Color { .adaptive(light: 0xF4F4F5, dark: 0x1C1C1E) }
    public static var quietText: Color { .adaptive(light: 0x6B6E74, dark: 0x9A9DA4) }
    public static var cardText: Color { .adaptive(light: 0x6B6E74, dark: 0xB4B7BD) }
    /// Only for large text, because its contrast is too low for small text.
    public static var summaryText: Color { .adaptive(light: 0x85888E, dark: 0x7C7F86) }
    public static var line: Color { .adaptive(light: 0xEDEDEF, dark: 0x232326) }
    public static var destructive: Color { .adaptive(light: 0xC4231C, dark: 0xFF7B72) }
    public static var statusOn: Color { .adaptive(light: 0x1E9E55, dark: 0x34C06E) }
    public static var statusBusy: Color { .adaptive(light: 0xD97F00, dark: 0xF2A33A) }
}

extension Color {
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if os(macOS)
            Color(
                nsColor: NSColor(name: nil) {
                    let isDark = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    return NSColor(Color(hex: isDark ? dark : light))
                }
            )
        #else
            Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }

    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double(hex >> 16 & 0xFF) / 255,
            green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
