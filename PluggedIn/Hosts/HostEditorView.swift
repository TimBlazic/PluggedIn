import DesignSystem
import PluggedInCore
import SwiftUI

struct HostEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HostDraft
    @State private var hasSavingFailed = false
    @State private var isChoosingPicture = false
    private let host: Host

    init(host: Host) {
        self.host = host
        _draft = State(initialValue: HostDraft(host))
    }

    var body: some View {
        NavigationStack {
            Form {
                HostFields(draft: $draft)
                Section {
                    Button {
                        isChoosingPicture = true
                    } label: {
                        LabeledContent("Picture", value: draft.chosenMachine?.name ?? "Automatic")
                    }
                    .foregroundStyle(.ink)
                }
                WakeFields(draft: $draft, helpers: model.hosts.filter { $0.id != host.id })
            }
            .navigationTitle("Edit computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetAction("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetAction("Save", systemImage: "checkmark") { Task { await save() } }
                        .disabled(draft.host == nil)
                }
            }
            .sheet(isPresented: $isChoosingPicture) {
                // The picture is saved at once, so the draft has to know it too.
                draft.chosenMachine = model.hosts.first { $0.id == host.id }?.chosenMachine
            } content: {
                PicturePicker(hostID: host.id)
            }
            .alert("Couldn't save the computer", isPresented: $hasSavingFailed) {}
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

/// What the app needs to know to reach a computer.
struct HostFields: View {
    @Binding var draft: HostDraft

    var body: some View {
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

    private func portField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct WakeFields: View {
    @Binding var draft: HostDraft
    let helpers: [Host]

    var body: some View {
        Section {
            TextField("Network card address", text: $draft.macAddress)
                .keyboardType(.asciiCapable)
                .verbatimInput()
            if !draft.macAddress.isEmpty {
                Picker("Woken by", selection: $draft.wakeHelper) {
                    Text("No computer").tag(Host.ID?.none)
                    ForEach(helpers) { Text($0.name).tag(Host.ID?.some($0.id)) }
                }
            }
        } header: {
            Text("Wake when asleep")
        } footer: {
            Text(
                "The address looks like 3c:22:fb:12:34:56. Another computer that's on and on the same network sends the signal."
            )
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
        HostEditorView(host: .samples[0]).environment(AppModel(dependencies: .demo()))
    }
#endif
