import SwiftUI

extension EnvironmentValues {
    public var verticalBarEdge: HorizontalEdge? {
        #if compiler(>=6.4) && os(iOS)
            if #available(iOS 27.1, *) { return toolbarVerticalEdge }
        #endif
        return nil
    }
}

extension View {
    /// Keep essential actions on the side, including compact paste and progress controls.
    @ViewBuilder
    public func verticalToolbarItem<Item: View>(
        placement: ToolbarItemPlacement,
        isPresented: Bool,
        @ViewBuilder item: () -> Item
    ) -> some View {
        #if compiler(>=6.4) && os(iOS)
            if #available(iOS 27.1, *) {
                toolbar {
                    if isPresented {
                        ToolbarItem(placement: placement) { item() }
                            .axisBehavior(.verticalPreferred)
                            .visibilityPriority(.high)
                    }
                }
            } else {
                self
            }
        #else
            self
        #endif
    }

    /// Share the system menu with any actions that no longer fit on the vertical bar.
    public func moreActions<Actions: View>(@ViewBuilder _ actions: () -> Actions) -> some View {
        modifier(MoreActions(actions: actions()))
    }
}

private struct MoreActions<Actions: View>: ViewModifier {
    @Environment(\.verticalBarEdge) private var edge
    let actions: Actions

    func body(content: Content) -> some View {
        #if compiler(>=6.4) && os(iOS)
            if #available(iOS 27.1, *) {
                content.toolbar {
                    if edge != nil {
                        ToolbarOverflowMenu { actions }
                    } else {
                        menu
                    }
                }
            } else {
                content.toolbar { menu }
            }
        #else
            content.toolbar { menu }
        #endif
    }

    private var menu: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis") { actions }
        }
    }
}

/// Use the system symbol on a vertical bar and keep the text on horizontal bars.
public struct SheetAction: View {
    @Environment(\.verticalBarEdge) private var edge
    private let title: LocalizedStringKey
    private let symbol: String
    private let action: () -> Void

    public init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = systemImage
        self.action = action
    }

    public var body: some View {
        if edge != nil {
            Button(title, systemImage: symbol, action: action)
        } else {
            Button(title, action: action)
        }
    }
}

extension GeometryProxy {
    /// Local coordinates, so the two sides can differ in width when a toolbar takes one edge.
    public var activeFold: CGRect? {
        #if compiler(>=6.4) && os(iOS)
            if #available(iOS 27.1, *) {
                return reservedRegions(kind: .division).first?.frame
            }
        #endif
        return nil
    }
}

/// Widths for a pair of columns in a regular-width page.
public struct PageColumns: Equatable, Sendable {
    public let leading: CGFloat
    public let spacing: CGFloat

    public init?(_ proxy: GeometryProxy, minimumWidth: CGFloat, spacing: CGFloat) {
        self.init(
            width: proxy.size.width,
            fold: proxy.activeFold,
            minimumWidth: minimumWidth,
            spacing: spacing
        )
    }

    init?(width: CGFloat, fold: CGRect?, minimumWidth: CGFloat, spacing: CGFloat) {
        if let fold, fold.height > fold.width {
            leading = fold.minX - spacing / 2
            self.spacing = fold.width + spacing
        } else {
            leading = (width - spacing) / 2
            self.spacing = spacing
        }
        guard min(leading, width - leading - self.spacing) >= minimumWidth else { return nil }
    }
}

extension View {
    /// Keep a fixed input or action bar on one side of a book fold.
    public func avoidingVerticalFold() -> some View {
        modifier(FoldPadding())
    }
}

private struct FoldPadding: ViewModifier {
    @State private var leading: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.leading, leading)
            .onGeometryChange(for: CGFloat.self) { proxy in
                guard let fold = proxy.activeFold, fold.height > fold.width else { return 0 }
                return fold.maxX
            } action: {
                leading = $0
            }
    }
}
