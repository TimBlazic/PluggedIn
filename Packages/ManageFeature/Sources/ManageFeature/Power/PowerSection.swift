import SwiftUI

struct PowerSection: View {
    let model: PowerModel

    var body: some View {
        Section {
            ForEach(PowerAction.allCases) { action in
                Button(action.title, systemImage: action.symbol, role: action.role) {
                    Task { await model.ask(for: action) }
                }
            }
            .disabled(model.isWorking)
        } header: {
            Text("Power")
        } footer: {
            if model.isWorking {
                Text("Working…")
            } else if let outcome = model.outcome {
                Text(verbatim: outcome)
            }
        }
    }
}

/// Belongs on the whole list, because a list may repeat what is attached to a section for each row.
struct PowerAlerts: ViewModifier {
    @Bindable var model: PowerModel

    func body(content: Content) -> some View {
        content
            .alert(
                model.confirmation.map { "\($0.action.title) \(model.hostName)?" } ?? "",
                isPresented: Binding(isPresenting: $model.confirmation),
                presenting: model.confirmation
            ) { confirmation in
                Button("Cancel", role: .cancel) {}
                Button(confirmation.action.title, role: confirmation.action.role) {
                    Task { await model.perform(confirmation.action) }
                }
            } message: {
                Text(verbatim: $0.message)
            }
            .administratorPrompt(
                isPresented: Binding(isPresenting: $model.needsPassword),
                hostName: model.hostName
            ) { [action = model.needsPassword] password in
                guard let action else { return }
                Task { await model.perform(action, password: password) }
            }
            .alert($model.notice)
    }
}

extension PowerAction {
    fileprivate var role: ButtonRole? {
        switch self {
        case .lock, .sleep: nil
        case .restart, .shutDown: .destructive
        }
    }
}
