import DesignSystem
import SwiftUI

struct PowerSheet: View {
    @State private var height: CGFloat = 340
    let model: PowerModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(PowerAction.allCases) { action in
                    Button {
                        Task { await model.ask(for: action) }
                    } label: {
                        HStack(spacing: 18) {
                            Image(systemName: action.symbol).font(.system(size: 22)).frame(width: 30)
                            Text(action.title).textRole(.menuAction)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.ink)
                        .frame(minHeight: 60)
                        .contentShape(.rect)
                    }
                }
                .disabled(model.isWorking)
                .opacity(model.isWorking ? 0.35 : 1)
                if let message {
                    Text(verbatim: message)
                        .textRole(.status)
                        .foregroundStyle(.quietText)
                        .padding(.vertical, 12)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .modifier(PowerAlerts(model: model))
    }

    private var message: String? { model.isWorking ? "Working…" : model.outcome }
}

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
