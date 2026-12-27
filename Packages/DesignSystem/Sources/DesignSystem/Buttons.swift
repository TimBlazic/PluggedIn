import SwiftUI

/// A capsule across the whole width.
public struct WideButtonStyle: ButtonStyle {
    public enum Kind: Sendable {
        /// At most one on a screen.
        case main
        case second
    }

    @Environment(\.isEnabled) private var isEnabled
    private let kind: Kind

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textRole(.button)
            .multilineTextAlignment(.center)
            .foregroundStyle(kind == .main ? .onInk : .ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(kind == .main ? .ink : .quietFill, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.35)
            .contentShape(.capsule)
    }

    init(_ kind: Kind) {
        self.kind = kind
    }
}

extension ButtonStyle where Self == WideButtonStyle {
    public static func wide(_ kind: WideButtonStyle.Kind) -> Self { WideButtonStyle(kind) }
}

/// A capsule as wide as its text. The system's prominent style writes white text on the ink tint, which is
/// white in dark mode.
public struct SmallButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let kind: WideButtonStyle.Kind

    init(_ kind: WideButtonStyle.Kind) {
        self.kind = kind
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(kind == .main ? .onInk : .ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(kind == .main ? .ink : .quietFill, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.35)
            .contentShape(.capsule)
    }
}

extension ButtonStyle where Self == SmallButtonStyle {
    public static func small(_ kind: WideButtonStyle.Kind) -> Self { SmallButtonStyle(kind) }
}

/// A symbol in a circle.
public struct RoundButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let diameter: CGFloat
    private let isProminent: Bool

    init(diameter: CGFloat, isProminent: Bool) {
        self.diameter = diameter
        self.isProminent = isProminent
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: diameter * 0.41, weight: .regular))
            .foregroundStyle(isProminent ? .onInk : .ink)
            .frame(width: diameter, height: diameter)
            .background(isProminent ? .ink : .quietFill, in: .circle)
            .opacity(configuration.isPressed ? 0.6 : isEnabled ? 1 : 0.35)
            .contentShape(.circle)
    }
}

extension ButtonStyle where Self == RoundButtonStyle {
    public static func round(_ diameter: CGFloat = 46, isProminent: Bool = false) -> Self {
        RoundButtonStyle(diameter: diameter, isProminent: isProminent)
    }
}
