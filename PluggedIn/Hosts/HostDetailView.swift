import ManageFeature
import PluggedInCore
import SwiftUI
import TerminalFeature

struct HostDetailView: View {
    let host: Host
    let open: (Route) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isPairing = false
    @State private var isEditing = false
    @State private var isChoosingPicture = false
    @State private var isConfirmingDelete = false
    @State private var hasDeletingFailed = false
    /// Starts the page again after pairing, because it stops trying when a computer isn't trusted.
    @State private var pairings = 0

    var body: some View {
        ComputerScreen(
            host: host,
            connector: model.dependencies.sessions,
            wakeHelper: model.wakeHelper(for: host),
            reachability: model.dependencies.reachability,
            commands: model.dependencies.savedCommands,
            choosePicture: { isChoosingPicture = true },
            openScreen: host.screen == nil ? nil : { open(.screen(host.id)) },
            openTerminal: { open(.terminal(host.id)) }
        )
        .id(Version(host, pairings: pairings))
        .toolbar {
            Menu("More", systemImage: "ellipsis") {
                Button("Edit", systemImage: "pencil") { isEditing = true }
                Button("Pair again", systemImage: "qrcode") { isPairing = true }
                Button("Delete computer", systemImage: "trash", role: .destructive) {
                    isConfirmingDelete = true
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            HostEditorView(host: host)
        }
        .sheet(isPresented: $isChoosingPicture) {
            PicturePicker(hostID: host.id)
        }
        .sheet(isPresented: $isPairing, onDismiss: { pairings += 1 }) {
            PairingView(app: model, host: host)
        }
        .alert("Delete \(host.name)?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { Task { await delete() } }
        } message: {
            Text(
                "You'll need to add and pair it again to connect. The computer keeps this iPhone's key until you run the setup script there with its undo option."
            )
        }
        .alert("Couldn't delete the computer", isPresented: $hasDeletingFailed) {}
    }

    private func delete() async {
        do {
            try await model.delete(host)
            dismiss()
        } catch {
            hasDeletingFailed = true
        }
    }

    private struct Version: Hashable {
        private let host: Host
        private let pairings: Int

        /// Another picture is no reason to connect again.
        init(_ host: Host, pairings: Int) {
            var host = host
            host.chosenMachine = nil
            self.host = host
            self.pairings = pairings
        }
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            HostDetailView(host: Host.samples[0]) { _ in }
        }
        .environment(AppModel(dependencies: .demo()))
    }
#endif
