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
        Form {
            Section {
                if draft.asksForUsername {
                    TextField("User name", text: $draft.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                SecureField("Password", text: $draft.password)
                    .textContentType(.password)
                    .onSubmit(connect)
                if draft.asksForDomain {
                    TextField("Domain (optional)", text: $draft.domain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("Screen sharing login")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if wasRejected {
                        Label("The computer didn't accept this login.", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                    Text(draft.hint)
                }
            }
            Section {
                Toggle("Save on this phone", isOn: $draft.isSaved)
            }
            Section {
                Button("Connect", action: connect)
                    .disabled(!draft.isComplete)
            }
        }
    }

    private func connect() {
        guard draft.isComplete else { return }
        submit(draft)
    }
}
