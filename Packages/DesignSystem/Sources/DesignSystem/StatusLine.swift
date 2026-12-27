import SwiftUI

/// A dot and the status in words, because color alone doesn't reach everyone.
public struct StatusLine: View {
    public enum Dot: Sendable {
        case on
        case busy
        case off
    }

    private let dot: Dot
    private let text: String

    public init(_ dot: Dot, _ text: String) {
        self.dot = dot
        self.text = text
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                switch dot {
                case .on: Circle().fill(.statusOn)
                case .busy: Circle().fill(.statusBusy)
                case .off: Circle().strokeBorder(.secondary, lineWidth: 1.5)
                }
            }
            .frame(width: 8, height: 8)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
            .accessibilityHidden(true)
            Text(text)
        }
    }
}
