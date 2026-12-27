import DesignSystem
import PluggedInCore
import SwiftUI

struct CredentialForm: View {
    let wasRejected: Bool
    let submit: (CredentialDraft) -> Void

    @State private var draft: CredentialDraft

    init(draft: CredentialDraft, wasRejected: Bool, submit: @escaping (CredentialDraft) -> Void) {
        self.wasRejected = wasRejected
        self.submit = submit
        _draft = State(initialValue: draft)
    }

    var body: some View {
        StepPage(Text("Log in to the screen")) {
            VStack(spacing: 10) {
                if draft.asksForUsername {
                    TextField("User name", text: $draft.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .fieldBackground()
                }
                SecureField("Password", text: $draft.password)
                    .textContentType(.password)
                    .onSubmit(connect)
                    .fieldBackground()
                if draft.asksForDomain {
                    TextField("Domain (optional)", text: $draft.domain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .fieldBackground()
                }
            }
            if wasRejected {
                Text("The computer didn't accept this login.")
                    .textRole(.body)
                    .foregroundStyle(.destructive)
                if let refusalHint = draft.refusalHint {
                    Text(refusalHint).textRole(.body).foregroundStyle(.ink)
                }
            }
            Text(draft.hint).textRole(.body).foregroundStyle(.quietText)
            Toggle("Save on this iPhone", isOn: $draft.isSaved).textRole(.body).foregroundStyle(.ink)
                .tint(.statusOn)
        } actions: {
            Button("Connect", action: connect)
                .buttonStyle(.wide(.main))
                .disabled(!draft.isComplete)
        }
    }

    private func connect() {
        guard draft.isComplete else { return }
        submit(draft)
    }
}
