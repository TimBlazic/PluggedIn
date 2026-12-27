import ManageFeature
import PluggedInCore
import ScreenFeature
import SwiftUI
import TerminalFeature

struct HostDetailView: View {
    let host: Host

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isPaired = true
    @State private var isPairing = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    @State private var hasDeletingFailed = false

    var body: some View {
        List {
            if !isPaired {
                Section {
                    Button("Pair this iPhone") { isPairing = true }
                } footer: {
                    Text("Pairing is needed once before you can connect.")
                }
            }
            Section {
                NavigationLink("Terminal") {
                    TerminalScreen(host: host, connector: dependencies.sessions)
                }
                if host.screen != nil {
                    NavigationLink("Screen") {
                        RemoteScreen(
                            host: host,
                            connector: dependencies.sessions,
                            credentials: dependencies.credentials,
                            engines: dependencies.screenEngines
                        )
                    }
                }
                NavigationLink("Manage") {
                    ManageScreen(
                        host: host,
                        connector: dependencies.sessions,
                        wakeHelper: model.wakeHelper(for: host),
                        reachability: dependencies.reachability,
                        commands: dependencies.savedCommands
                    )
                }
            }
            Section {
                LabeledContent("Address", value: host.address.description)
                LabeledContent("SSH port", value: host.port.description)
                LabeledContent("User name", value: host.username)
                LabeledContent("System", value: host.platform.name)
            }
            Section {
                if isPaired {
                    Button("Pair again") { isPairing = true }
                }
                Button("Delete computer", role: .destructive) { isConfirmingDelete = true }
                    .confirmationDialog(
                        "Delete \(host.name)?",
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) { Task { await delete() } }
                    } message: {
                        Text("You'll need to add and pair it again to connect.")
                    }
            }
        }
        .navigationTitle(host.name)
        .toolbar {
            Button("Edit") { isEditing = true }
        }
        .sheet(isPresented: $isEditing) {
            HostEditorView(host: host)
        }
        .sheet(isPresented: $isPairing) {
            PairingView(app: model, host: host)
        }
        .task(id: isPairing) { isPaired = await model.isPaired(host) }
        .alert("Couldn't delete the computer", isPresented: $hasDeletingFailed) {}
    }

    private var dependencies: AppDependencies { model.dependencies }

    private func delete() async {
        do {
            try await model.delete(host)
            dismiss()
        } catch {
            hasDeletingFailed = true
        }
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            HostDetailView(host: Host.samples[0])
        }
        .environment(AppModel(dependencies: .demo()))
    }
#endif
