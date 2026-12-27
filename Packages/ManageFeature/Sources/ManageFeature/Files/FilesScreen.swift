import DesignSystem
import PhotosUI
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
    @State private var isChoosingFiles = false
    @State private var isChoosingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(runner: HostRunner) {
        _model = State(initialValue: FilesModel(runner: runner))
    }

    var body: some View {
        browser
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

    private var browser: some View {
        content
            .navigationTitle(model.folder.map { DisplayText.line($0.name) } ?? "Files")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(!model.trail.isEmpty)
            .toolbar { toolbar }
            .gesture(EdgeSwipe(isEnabled: !model.trail.isEmpty) { Task { await model.goBack() } })
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if let transfer = model.transfer {
                        TransferBar(transfer: transfer, cancel: model.cancelTransfer)
                    }
                    if model.folder != nil, model.problem == nil {
                        SearchBar("Search this folder", text: $model.search)
                    }
                }
            }
            .background(.page)
            .task { await model.start() }
            .onDisappear { model.close() }
            .sheet(item: $previewed, onDismiss: previewClosed) { file in
                FilePreviewView(file: file, model: model) { downloadAfterPreview = file }
            }
            .sheet(item: $model.downloaded) { DownloadedFileView(file: $0) }
            .fileImporter(
                isPresented: $isChoosingFiles,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                if let files = try? result.get() { model.upload(files.map(UploadItem.file)) }
            }
            .photosPicker(
                isPresented: $isChoosingPhotos,
                selection: $photos,
                matching: .any(of: [.images, .videos]),
                preferredItemEncoding: .current
            )
            .onChange(of: photos) {
                guard !photos.isEmpty else { return }
                model.upload(photos.map(UploadItem.photo))
                photos = []
            }
            .alert(
                model.conflict.map { "\($0.name) already exists" } ?? "",
                isPresented: .constant(model.conflict != nil),
                presenting: model.conflict
            ) { conflict in
                Button("Keep Both") { conflict.answer(.keepBoth) }
                if conflict.canReplace {
                    Button("Replace", role: .destructive) { conflict.answer(.replace) }
                }
                Button("Skip", role: .cancel) { conflict.answer(.skip) }
            } message: { conflict in
                if conflict.isForAll {
                    Text("Your answer also goes for the other files of this upload that already exist.")
                }
            }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if !model.trail.isEmpty {
            ToolbarItem(placement: .topBarLeading) { backButton }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Upload", systemImage: "square.and.arrow.up") {
                Button("Photos and Videos", systemImage: "photo") { isChoosingPhotos = true }
                Button("Files", systemImage: "folder") { isChoosingFiles = true }
            }
            .disabled(model.folder == nil || model.transfer != nil)
            menu
        }
    }

    private var nameField: some View {
        TextField("Name", text: $name)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    /// Works like the system's own: a tap goes back one folder, and holding it shows the whole way.
    private var backButton: some View {
        Menu {
            ForEach(model.trail.reversed(), id: \.self) { folder in
                Button(DisplayText.line(folder.name)) { Task { await model.show(folder) } }
            }
            Button(model.hostName) { dismiss() }
        } label: {
            Label("Back", systemImage: "chevron.backward")
        } primaryAction: {
            Task { await model.goBack() }
        }
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("New Folder", systemImage: "folder.badge.plus") {
                name = ""
                isNamingFolder = true
            }
            Button("Home Folder", systemImage: "house") { Task { await model.showHome() } }
            Toggle("Show Hidden Files", isOn: $model.showsHidden)
            Button("Close Files", systemImage: "xmark") { dismiss() }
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
            if let parent = model.parent, parent != model.trail.last {
                Button {
                    Task { await model.show(parent) }
                } label: {
                    Text("Up to \(DisplayText.line(parent.name))")
                        .textRole(.body)
                        .foregroundStyle(.quietText)
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .quietListRow()
            }
            ForEach(model.visible) { file in
                Button {
                    open(file)
                } label: {
                    FileRow(file: file, thumbnails: model.thumbnails)
                }
                .buttonStyle(.plain)
                .disabled(file.kind == .other)
                .quietListRow()
                .swipeActions {
                    Button("Delete", role: .destructive) { deleted = file }.tint(.red)
                    Button("Rename") { rename(file) }.tint(.gray)
                }
                .contextMenu { actions(for: file) }
            }
            if model.visible.isEmpty {
                Text(model.search.isEmpty ? "Nothing here" : "Nothing found")
                    .textRole(.body)
                    .foregroundStyle(.quietText)
                    .frame(minHeight: 66)
                    .quietListRow()
            }
        }
        .quietList()
        // Every folder starts at its top.
        .id(model.folder)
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

    private func previewClosed() {
        model.closePreview()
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

/// A swipe from the left edge, which the system offers only together with its own back button.
private struct EdgeSwipe: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let recognizer = UIScreenEdgePanGestureRecognizer()
        recognizer.edges = .left
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        let distance = recognizer.translation(in: recognizer.view).x
        let speed = recognizer.velocity(in: recognizer.view).x
        if distance > 80 || (distance > 20 && speed > 500) { action() }
    }
}

private struct FileRow: View {
    let file: RemoteFile
    let thumbnails: Thumbnails

    var body: some View {
        HStack(spacing: 14) {
            FileIcon(file: file, thumbnails: thumbnails)
            Text(verbatim: DisplayText.line(file.path.name))
                .foregroundStyle(.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(.quietText).monospacedDigit().layoutPriority(1)
        }
        .textRole(.body)
        .frame(minHeight: 66)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(file.kind == .folder ? "Folder" : "")
    }

    private var value: String {
        switch file.kind {
        case .file: file.size?.formatted(.byteCount(style: .file)) ?? ""
        case .folder: ""
        case .link: "Link"
        case .other: "Special file"
        }
    }
}

private struct TransferBar: View {
    let transfer: FilesModel.Transfer
    let cancel: () -> Void

    private var title: String {
        let action = transfer.direction == .upload ? "Uploading" : "Downloading"
        guard transfer.count > 1 else { return "\(action) \(transfer.name)" }
        return "\(action) \(transfer.position) of \(transfer.count)  \(transfer.name)"
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                    .textRole(.status)
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                if let fraction = transfer.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            Button("Cancel", systemImage: "xmark", action: cancel).buttonStyle(.round(44))
        }
        .tint(.ink)
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.quietFill, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }
}
