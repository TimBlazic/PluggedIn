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
    @State private var isZoomed = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(DisplayText.line(file.path.name))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetAction("Done", systemImage: "checkmark") { dismiss() }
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
            TextPreview(text: text, isCut: isCut)
        case .image(let image):
            ZoomableImage(image: image, label: DisplayText.line(file.path.name), isZoomed: $isZoomed)
                // Moving around in a large picture would close the sheet.
                .interactiveDismissDisabled(isZoomed)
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

/// Text that gets larger and smaller with a pinch, and still wraps to the width of the phone.
private struct TextPreview: View {
    let text: String
    let isCut: Bool

    @ScaledMetric(relativeTo: .footnote) private var fontSize = 13
    @State private var scale = 1.0
    @State private var scaleBefore: Double?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if isCut {
                    Text("Only the start of the file is shown.").foregroundStyle(.secondary)
                }
                Text(verbatim: text.isEmpty ? "This file is empty." : text)
                    .font(.system(size: fontSize * scale, design: .monospaced))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { pinch in
                    let start = scaleBefore ?? scale
                    scaleBefore = start
                    // Steps, because a long text takes a moment to lay out again.
                    let wanted = (start * pinch.magnification * 10).rounded() / 10
                    scale = min(max(wanted, 0.6), 4)
                }
                .onEnded { _ in scaleBefore = nil }
        )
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
                    SheetAction("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
