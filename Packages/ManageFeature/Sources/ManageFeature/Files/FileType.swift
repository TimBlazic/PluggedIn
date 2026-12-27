import UniformTypeIdentifiers

/// What a file is, going by its name.
enum FileType {
    case image, video, audio, pdf, document, spreadsheet, presentation, text, code, archive, app, other

    init(name: String) {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else {
            self = .other
            return
        }
        self =
            Self.kinds.first { _, types in types.contains { type.conforms(to: $0) } }?.0
            ?? (Self.documentExtensions.contains((name as NSString).pathExtension.lowercased())
                ? .document : .other)
    }

    /// From the most to the least specific, because source code is text too.
    private static let kinds: [(FileType, [UTType])] = [
        (.pdf, [.pdf]), (.image, [.image]), (.video, [.movie]), (.audio, [.audio]),
        (.spreadsheet, [.spreadsheet, .commaSeparatedText]), (.presentation, [.presentation]),
        (.document, [.rtf, .html, .epub]), (.app, [.application, .executable]),
        (.archive, [.archive, .diskImage]), (.code, [.sourceCode, .json, .xml, .propertyList, .yaml]),
        (.text, [.text]),
    ]
    private static let documentExtensions: Set<String> = ["doc", "docx", "odt", "pages"]

    var symbol: String {
        switch self {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "text.document"
        case .document: "text.document"
        case .spreadsheet: "tablecells"
        case .presentation: "play.rectangle"
        case .text: "text.alignleft"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .archive: "archivebox"
        case .app: "app.dashed"
        case .other: "document"
        }
    }

    /// Whether a picture of the contents says more than a symbol.
    var hasThumbnail: Bool {
        switch self {
        case .image, .video, .pdf, .document, .spreadsheet, .presentation: true
        case .audio, .text, .code, .archive, .app, .other: false
        }
    }
}
