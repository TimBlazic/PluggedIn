import DesignSystem
import PluggedInCore
import QuickLook
import SwiftUI

struct FilePreviewView: View {
    let file: RemoteFile
    let model: FilesModel
    let download: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var preview: FilePreview?
    @State private var problem: Problem?
    @State private var progress: Double?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(DisplayText.line(file.path.name))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Download", systemImage: "arrow.down.circle") {
                            download()
                            dismiss()
                        }
                        .disabled(model.transfer != nil)
                    }
                }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch preview {
        case .text(let text, let isCut):
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isCut {
                        Text("Only the start of the file is shown.").foregroundStyle(.secondary)
                    }
                    Text(verbatim: text.isEmpty ? "This file is empty." : text)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        case .image(let image):
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(DisplayText.line(file.path.name))
        case .document(let copy):
            DocumentView(url: copy.url).ignoresSafeArea(edges: .bottom)
        case nil:
            if let problem {
                ContentUnavailableView(
                    "No preview",
                    systemImage: "doc",
                    description: Text(verbatim: problem.message)
                )
            } else {
                VStack(spacing: 16) {
                    if let progress {
                        ProgressView(value: progress).frame(maxWidth: 200)
                    } else {
                        ProgressView()
                    }
                    Text("Loading…").textRole(.status).foregroundStyle(.quietText)
                }
            }
        }
    }

    private func load() async {
        do {
            preview = try await model.preview(file) { completed, total in
                guard let total = total ?? file.size, total > 0 else { return }
                progress = min(Double(completed) / Double(total), 1)
            }
        } catch {
            problem = Problem(error, on: model.hostName)
        }
    }
}

/// Shows a document, a video or a recording with the viewer that is part of iOS.
private struct DocumentView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        private let url: URL

        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
            -> any QLPreviewItem
        { url as NSURL }
    }
}

struct DownloadedFileView: View {
    let file: DownloadedFile
    @State private var opened: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(file.url.lastPathComponent, systemImage: "checkmark.circle")
            } description: {
                Text("Share it or save it to Files. Plugged In deletes its own copy when you close this.")
            } actions: {
                ShareLink("Share or Save", item: file.url).buttonStyle(.small(.main))
                if FilePreview.isDocument(file.url.lastPathComponent) {
                    Button("Open") { opened = file.url }.buttonStyle(.small(.second))
                }
            }
            .quickLookPreview($opened)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
