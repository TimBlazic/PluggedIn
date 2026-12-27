import PluggedInCore
import SwiftUI

struct FilePreviewView: View {
    let file: RemoteFile
    let model: FilesModel
    let download: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var preview: FilePreview?
    @State private var problem: Problem?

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
        case nil:
            if let problem {
                ContentUnavailableView(
                    "No preview",
                    systemImage: "doc",
                    description: Text(verbatim: problem.message)
                )
            } else {
                ProgressView("Loading…")
            }
        }
    }

    private func load() async {
        do {
            preview = try await model.preview(file)
        } catch {
            problem = Problem(error, on: model.hostName)
        }
    }
}

struct DownloadedFileView: View {
    let file: DownloadedFile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(file.url.lastPathComponent, systemImage: "checkmark.circle")
            } description: {
                Text("Share it or save it to Files. Plugged In deletes its own copy when you close this.")
            } actions: {
                ShareLink("Share or Save", item: file.url)
                    .buttonStyle(.borderedProminent)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
