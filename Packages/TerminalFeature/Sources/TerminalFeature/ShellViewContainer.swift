import SwiftUI

struct ShellViewContainer: UIViewRepresentable {
    let model: TerminalModel
    @Binding var fontSize: Double
    let isFocused: Bool

    func makeUIView(context: Context) -> ShellView {
        let view = ShellView(model: model, fontSize: fontSize)
        view.onPinch = { fontSize = $0 }
        model.surface = view
        return view
    }

    func updateUIView(_ view: ShellView, context: Context) {
        if view.font.pointSize != fontSize {
            view.font = ShellView.font(ofSize: fontSize)
        }
        guard isFocused != context.coordinator.wasFocused else { return }
        context.coordinator.wasFocused = isFocused
        // Changing the first responder lays out the window, which must not happen during a SwiftUI update.
        Task { _ = isFocused ? view.becomeFirstResponder() : view.resignFirstResponder() }
    }

    static func dismantleUIView(_ view: ShellView, coordinator: Coordinator) {
        // Without this, SwiftTerm's display link keeps the view alive.
        view.updateUiClosed()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var wasFocused = false
    }
}
