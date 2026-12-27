import PluggedInCore
import SwiftUI

struct HostListView: View {
    @Environment(AppModel.self) private var model
    @State private var isAdding = false
    @State private var hasLoadingFailed = false

    var body: some View {
        NavigationStack {
            List(model.hosts) { host in
                NavigationLink(value: host.id) {
                    LabeledContent {
                        EmptyView()
                    } label: {
                        Text(host.name)
                        Text(host.address.description)
                    }
                }
            }
            .overlay { emptyState }
            .navigationTitle("Computers")
            .navigationDestination(for: Host.ID.self) { id in
                if let host = model.hosts.first(where: { $0.id == id }) {
                    HostDetailView(host: host)
                }
            }
            .toolbar {
                Button("Add computer", systemImage: "plus") { isAdding = true }
                    .disabled(hasLoadingFailed)
            }
            .sheet(isPresented: $isAdding) {
                PairingView(app: model)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var emptyState: some View {
        if hasLoadingFailed {
            ContentUnavailableView {
                Label("Couldn't open your computers", systemImage: "exclamationmark.triangle")
            } actions: {
                Button("Try again") { Task { await load() } }
            }
        } else if model.hosts.isEmpty {
            ContentUnavailableView(
                "No computers yet",
                systemImage: "desktopcomputer",
                description: Text("Add a computer to connect to it from here.")
            )
        }
    }

    private func load() async {
        do {
            try await model.load()
            hasLoadingFailed = false
        } catch {
            hasLoadingFailed = true
        }
    }
}

#if DEBUG
    #Preview {
        HostListView().environment(AppModel(dependencies: .demo()))
    }
#endif
