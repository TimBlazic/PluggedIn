import SwiftUI

/// The roles text can have, with the sizes from `docs/design.md`.
public enum TextRole: CaseIterable, Sendable {
    case summary
    case computerName
    case stepTitle
    case question
    case rowName
    case menuAction
    case cardName
    case header
    case body
    case button
    case pictureName
    case status
    case caption

    var size: CGFloat {
        switch self {
        case .summary: 42
        case .computerName: 38
        case .stepTitle: 34
        case .question: 26
        case .rowName: 22
        case .menuAction: 20
        case .cardName: 19
        case .header: 18
        case .body, .button: 17
        case .pictureName: 16
        case .status: 15
        case .caption: 14
        }
    }

    var weight: Font.Weight {
        switch self {
        case .summary, .computerName, .stepTitle, .question, .cardName, .header, .button: .semibold
        case .rowName, .menuAction, .pictureName: .medium
        case .body, .status, .caption: .regular
        }
    }

    var tracking: CGFloat {
        switch self {
        case .summary: -1.9
        case .computerName: -1.5
        case .stepTitle: -1.4
        case .question: -0.9
        case .rowName: -0.55
        case .menuAction: -0.4
        case .cardName: -0.5
        case .header: -0.2
        case .body, .button, .pictureName, .status, .caption: 0
        }
    }

    /// The system style whose Dynamic Type growth this role follows. Large text grows less.
    var relative: Font.TextStyle {
        switch self {
        case .summary, .computerName, .stepTitle: .largeTitle
        case .question: .title
        case .rowName, .menuAction: .title2
        case .cardName, .header: .title3
        case .body, .button: .body
        case .pictureName: .callout
        case .status: .subheadline
        case .caption: .footnote
        }
    }
}

extension View {
    public func textRole(_ role: TextRole) -> some View { modifier(RoleModifier(role: role)) }
}

private struct RoleModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let role: TextRole

    init(role: TextRole) {
        self.role = role
        _size = ScaledMetric(wrappedValue: role.size, relativeTo: role.relative)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: role.weight))
            .tracking(role.tracking * size / role.size)
    }
}
