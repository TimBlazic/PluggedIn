import PluggedInCore
import SwiftUI

struct FilesScreen: View {
    @State private var model: FilesModel
    @State private var previewed: RemoteFile?
    /// Starts once the preview has closed, so that two sheets never overlap.
    @State private var downloadAfterPreview: RemoteFile?
    @State private var deleted: RemoteFile?
    @State private var renamed: RemoteFile?
    @State private var isNamingFolder = false
    @State private var isChoosingUpload = false
    @State private var name = ""

    init(runner: HostRunner) {
        _model = State(initialValue: FilesModel(runner: runner))
    }

    var body: some View {
        content
            .navigationTitle(model.folder.map { DisplayText.line($0.name) } ?? "Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { menu }
            .safeAreaInset(edge: .bottom) {
                if let transfer = model.transfer {
                    TransferBar(transfer: transfer, cancel: model.cancelTransfer)
                }
            }
            .task { await model.start() }
            .onDisappear { model.close() }
            .sheet(item: $previewed, onDismiss: startWaitingDownload) { file in
                FilePreviewView(file: file, model: model) { downloadAfterPreview = file }
            }
            .sheet(item: $model.downloaded) { DownloadedFileView(file: $0) }
            .fileImporter(isPresented: $isChoosingUpload, allowedContentTypes: [.data]) { result in
                if let file = try? result.get() { model.upload(file) }
            }
            .alert("New folder", isPresented: $isNamingFolder) {
                nameField
                Button("Cancel", role: .cancel) {}
                Button("Create") { Task { [name] in await model.createFolder(named: name) } }
            }
            .alert("Rename", isPresented: Binding(isPresenting: $renamed), presenting: renamed) { file in
                nameField
                Button("Cancel", role: .cancel) {}
                Button("Rename") { Task { [name] in await model.rename(file, to: name) } }
            }
            .alert(
                deleted.map { "Delete \(DisplayText.line($0.path.name, limit: 120))?" } ?? "",
                isPresented: Binding(isPresenting: $deleted),
                presenting: deleted
            ) { file in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { Task { await model.delete(file) } }
            } message: { _ in
                Text("It's deleted from \(model.hostName) right away and doesn't go to the trash.")
            }
            .alert($model.notice)
    }

    private var nameField: some View {
        TextField("Name", text: $name)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("New Folder", systemImage: "folder.badge.plus") {
                name = ""
                isNamingFolder = true
            }
            Button("Upload File", systemImage: "square.and.arrow.up") { isChoosingUpload = true }
                .disabled(model.transfer != nil)
            Button("Home Folder", systemImage: "house") { Task { await model.showHome() } }
            Toggle("Show Hidden Files", isOn: $model.showsHidden)
        }
        .disabled(model.folder == nil)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = model.problem {
            ProblemView(problem: problem) { Task { await model.start() } }
        } else if model.folder == nil {
            ProgressView("Opening files…")
        } else {
            list
        }
    }

    private var list: some View {
        List {
            if let parent = model.parent {
                Button {
                    Task { await model.show(parent) }
                } label: {
                    Label("Up to \(DisplayText.line(parent.name))", systemImage: "arrow.up")
                }
            }
            ForEach(model.visible) { file in
                Button {
                    open(file)
                } label: {
                    FileRow(file: file)
                }
                .foregroundStyle(.primary)
                .disabled(file.kind == .other)
                .swipeActions {
                    Button("Delete", role: .destructive) { deleted = file }
                    Button("Rename") { rename(file) }
                }
                .contextMenu { actions(for: file) }
            }
            if model.visible.isEmpty {
                Text("Nothing here").foregroundStyle(.secondary)
            }
        }
        .disabled(model.isLoading)
        .refreshable { await model.refresh() }
    }

    @ViewBuilder
    private func actions(for file: RemoteFile) -> some View {
        if file.kind == .file {
            Button("Download", systemImage: "arrow.down.circle") { model.download(file) }
                .disabled(model.transfer != nil)
        }
        Button("Rename", systemImage: "pencil") { rename(file) }
        Button("Delete", systemImage: "trash", role: .destructive) { deleted = file }
    }

    private func startWaitingDownload() {
        guard let file = downloadAfterPreview else { return }
        downloadAfterPreview = nil
        model.download(file)
    }

    private func rename(_ file: RemoteFile) {
        name = file.path.name
        renamed = file
    }

    private func open(_ file: RemoteFile) {
        switch file.kind {
        case .folder: Task { await model.show(file.path) }
        case .file: previewed = file
        case .link:
            Task {
                if await model.isFolder(file) {
                    await model.show(file.path)
                } else {
                    previewed = file
                }
            }
        case .other: break
        }
    }
}

private struct FileRow: View {
    let file: RemoteFile

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading) {
                    Text(verbatim: DisplayText.line(file.path.name))
                    if let modified = file.modified {
                        Text(modified, format: .dateTime.day().month().year())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(.tint).accessibilityLabel(kind)
            }
            Spacer()
            if file.kind == .file, let size = file.size {
                Text(size, format: .byteCount(style: .file))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }

    private var symbol: String {
        switch file.kind {
        case .file: "doc"
        case .folder: "folder"
        case .link: "arrowshape.turn.up.right"
        case .other: "questionmark.square.dashed"
        }
    }

    private var kind: LocalizedStringKey {
        switch file.kind {
        case .file: "File"
        case .folder: "Folder"
        case .link: "Link"
        case .other: "Special file"
        }
    }
}

private struct TransferBar: View {
    let transfer: FilesModel.Transfer
    let cancel: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(transfer.direction == .upload ? "Uploading" : "Downloading") \(transfer.name)")
                    .font(.subheadline)
                    .lineLimit(1)
                if let fraction = transfer.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            Button("Cancel", action: cancel)
        }
        .padding()
        .background(.bar)
    }
}
