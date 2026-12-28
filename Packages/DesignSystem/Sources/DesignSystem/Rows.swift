import SwiftUI

/// A name on the left and a value on the right.
public struct ValueRow: View {
    private let name: String
    private let value: String?
    private let opensMore: Bool

    /// - Parameter opensMore: Shows a chevron. Put the row in a button or link.
    public init(_ name: String, value: String? = nil, opensMore: Bool = false) {
        self.name = name
        self.value = value
        self.opensMore = opensMore
    }

    public var body: some View {
        HStack(spacing: 12) {
            Text(name).foregroundStyle(.ink)
            Spacer(minLength: 0)
            if let value {
                Text(value).foregroundStyle(.quietText).multilineTextAlignment(.trailing)
            }
            if opensMore {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.quietText)
                    .accessibilityHidden(true)
            }
        }
        .textRole(.body)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 54)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A row in a plain list, without dividers and in line with the other text.
    public func quietListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    public func quietList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(.page)
            .scrollDismissesKeyboard(.immediately)
    }
}

extension View {
    /// Let the system expand search from the side when the toolbar is vertical.
    public func listSearch(_ prompt: String, text: Binding<String>, isAvailable: Bool) -> some View {
        modifier(ListSearch(prompt: prompt, text: text, isAvailable: isAvailable))
    }
}

private struct ListSearch: ViewModifier {
    @Environment(\.verticalBarEdge) private var edge
    let prompt: String
    @Binding var text: String
    let isAvailable: Bool

    func body(content: Content) -> some View {
        if edge != nil && isAvailable {
            content
                .searchable(text: $text, placement: .toolbar, prompt: Text(prompt))
                #if os(iOS)
                    .searchToolbarBehavior(.minimize)
                #endif
        } else {
            content.safeAreaInset(edge: .bottom) {
                if isAvailable { SearchBar(prompt, text: $text) }
            }
        }
    }
}

/// Searches a list from the bottom of the screen.
public struct SearchBar: View {
    @Binding private var text: String
    private let prompt: String

    public init(_ prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    public var body: some View {
        BottomBar(prompt, text: $text, submit: {}) {
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark") { text = "" }.buttonStyle(.round(44))
            }
        }
        #if os(iOS)
            .textInputAutocapitalization(.never)
        #endif
        .autocorrectionDisabled()
        .submitLabel(.search)
    }
}

/// A text field in a capsule at the bottom of the screen.
public struct BottomBar<Accessory: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding private var text: String
    private let prompt: String
    private let submit: () -> Void
    private let accessory: Accessory

    public init(
        _ prompt: String,
        text: Binding<String>,
        submit: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.prompt = prompt
        self.submit = submit
        self.accessory = accessory()
        _text = text
    }

    public var body: some View {
        HStack(spacing: 8) {
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(.quietText))
                .textRole(.body)
                .onSubmit(submit)
            accessory
        }
        .padding(.leading, 22)
        .padding(.trailing, 6)
        .frame(minHeight: 56)
        .background(colorScheme == .dark ? .quietFill : .page, in: .capsule)
        .overlay {
            Capsule().strokeBorder(colorScheme == .dark ? .white.opacity(0.08) : .black.opacity(0.07))
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.08), radius: 17, y: 10)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .avoidingVerticalFold()
    }
}
