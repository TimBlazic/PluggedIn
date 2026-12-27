import DesignSystem
import PluggedInCore
import SwiftUI

/// Shows what a file is: its contents if the computer can draw them, otherwise a symbol for its type.
struct FileIcon: View {
    let file: RemoteFile
    let thumbnails: Thumbnails
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if file.kind == .folder {
                Image(systemName: "folder.fill").font(.system(size: 30)).foregroundStyle(.ink)
            } else if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44, alignment: .top)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.line))
                    .transition(.opacity)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(.quietText)
                    .frame(width: 44, height: 44)
                    .background(.quietFill, in: shape)
            }
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
        .task(id: file) {
            let loaded = await thumbnails.thumbnail(for: file)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10) }

    private var symbol: String {
        switch file.kind {
        case .link: "link"
        case .other: "gearshape"
        case .file, .folder: FileType(name: file.path.name).symbol
        }
    }
}
