import PluggedInCore
import SwiftUI

struct HostEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HostDraft
    @State private var hasSavingFailed = false
    private let isNew: Bool

    init(host: Host? = nil) {
        isNew = host == nil
        _draft = State(initialValue: host.map(HostDraft.init) ?? HostDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    TextField("Address", text: $draft.address)
                        .keyboardType(.URL)
                        .verbatimInput()
                    TextField("User name", text: $draft.username)
                        .verbatimInput()
                    portField("SSH port", text: $draft.port)
                    Picker("System", selection: $draft.platform) {
                        ForEach(HostPlatform.allCases, id: \.self) { Text($0.name) }
                    }
                } footer: {
                    Text("Use the computer's Tailscale name or address.")
                }
                Section {
                    Picker("Screen sharing", selection: $draft.screenKind) {
                        Text("Off").tag(HostDraft.ScreenKind.none)
                        Text("VNC").tag(HostDraft.ScreenKind.vnc)
                        Text("RDP").tag(HostDraft.ScreenKind.rdp)
                    }
                    if draft.screenKind != .none {
                        portField("Screen port", text: $draft.screenPort)
                    }
                }
            }
            .navigationTitle(isNew ? "Add computer" : "Edit computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(draft.host == nil)
                }
            }
            .alert("Couldn't save the computer", isPresented: $hasSavingFailed) {}
        }
    }

    private func portField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func save() async {
        guard let host = draft.host else { return }
        do {
            try await model.save(host)
            dismiss()
        } catch {
            hasSavingFailed = true
        }
    }
}

extension View {
    fileprivate func verbatimInput() -> some View {
        textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}

#if DEBUG
    #Preview {
        HostEditorView().environment(AppModel(dependencies: .demo()))
    }
#endif
