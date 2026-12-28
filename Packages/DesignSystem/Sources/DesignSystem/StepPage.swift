import SwiftUI

/// One step of a longer task: a large title, what it needs, and what to do next at the bottom.
public struct StepPage<Content: View, Actions: View>: View {
    @State private var columns: PageColumns?
    private let title: Text
    private let content: Content
    private let actions: Actions

    public init(_ title: Text, @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.content = content()
        self.actions = actions()
    }

    public var body: some View {
        ScrollView {
            let layout =
                columns.map { AnyLayout(HStackLayout(alignment: .top, spacing: $0.spacing)) }
                ?? AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
            layout {
                title
                    .textRole(.stepTitle)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .frame(width: columns?.leading, alignment: .leading)
                VStack(alignment: .leading, spacing: 24) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: PageColumns?.self) { proxy in
                guard let fold = proxy.activeFold, fold.height > fold.width else { return nil }
                return PageColumns(proxy, minimumWidth: 280, spacing: 32)
            } action: {
                columns = $0
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(.page)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) { actions }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .avoidingVerticalFold()
                .background(.page)
        }
    }
}

/// Frames a text field.
public struct FieldBackground: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .textRole(.body)
            .padding(.horizontal, 20)
            .frame(minHeight: 58)
            .background(.quietFill, in: .rect(cornerRadius: 20))
    }
}

extension View {
    public func fieldBackground() -> some View { modifier(FieldBackground()) }
}
