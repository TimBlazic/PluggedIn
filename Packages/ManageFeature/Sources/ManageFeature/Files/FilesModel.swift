import Foundation
import Observation
import PluggedInCore

@MainActor
@Observable
final class FilesModel {
    struct Transfer: Equatable {
        enum Direction { case upload, download }

        var name: String
        let direction: Direction
        var completed: Int64 = 0
        var total: Int64?
        /// Which of the picked files this is.
        var position = 1
        var count = 1

        var fraction: Double? {
            guard let total, total > 0 else { return nil }
            return min(max(Double(completed) / Double(total), 0), 1)
        }
    }

    var showsHidden = false
    var search = ""
    var notice: Problem?
    /// Ready for the owner to share or save.
    var downloaded: DownloadedFile? {
        didSet { if oldValue?.id != downloaded?.id { oldValue?.discard() } }
    }
    /// The copy behind the open preview.
    private var previewed: DownloadedFile? {
        didSet { oldValue?.discard() }
    }
    private(set) var folder: RemotePath?
    /// The folders the owner came through, the latest last.
    private(set) var trail: [RemotePath] = []
    private(set) var isLoading = false
    private(set) var problem: Problem?
    private(set) var transfer: Transfer?
    /// Waits for the owner's answer.
    private(set) var conflict: UploadConflict?
    private var files: [RemoteFile] = []
    private var home: RemotePath?
    private var opening: Task<any RemoteFileSystem, any Error>?
    private var transferTask: Task<Void, Never>?
    private var loadID = 0
    private let runner: HostRunner
    @ObservationIgnored private(set) lazy var thumbnails = Thumbnails(runner: runner) { [weak self] in
        guard let self else { throw CancellationError() }
        return try await fileSystem()
    }

    init(runner: HostRunner) {
        self.runner = runner
        TemporaryFolder.removeLeftovers()
    }

    var hostName: String { runner.host.name }
    var parent: RemotePath? { folder?.parent }

    /// Folders first, then by name.
    var visible: [RemoteFile] {
        let text = search.trimmingCharacters(in: .whitespaces)
        return files.filter {
            (showsHidden || !$0.path.name.hasPrefix("."))
                && (text.isEmpty || $0.path.name.localizedStandardContains(text))
        }.sorted { a, b in
            if (a.kind == .folder) != (b.kind == .folder) { return a.kind == .folder }
            return a.path.name.localizedStandardCompare(b.path.name) == .orderedAscending
        }
    }

    // MARK: Browsing

    /// Opens the home folder, or the last one again when the screen comes back.
    func start() async {
        await show(folder)
    }

    func refresh() async {
        await show(folder)
    }

    func showHome() async {
        await show(home)
    }

    func goBack() async {
        guard let last = trail.last else { return }
        await show(last)
    }

    /// Returning to a folder on the trail forgets everything after it, so going back never runs in circles.
    private func updateTrail(movingTo path: RemotePath) {
        if let index = trail.lastIndex(of: path) {
            trail.removeSubrange(index...)
        } else if let folder {
            trail.append(folder)
        }
    }

    /// Shows a folder. `nil` means the home folder.
    func show(_ target: RemotePath?) async {
        loadID += 1
        let id = loadID
        isLoading = true
        do {
            let system = try await fileSystem()
            let path: RemotePath
            if let target {
                path = target
            } else {
                path = try await system.homeDirectory()
                home = path
            }
            let contents = try await system.contents(of: path)
            guard id == loadID else { return }
            // The list came from the computer, so keep only what is really in this folder.
            files = contents.filter { $0.path.parent == path }
            if folder != path {
                search = ""
                updateTrail(movingTo: path)
            }
            folder = path
            problem = nil
        } catch {
            guard id == loadID else { return }
            forgetIfClosed(error)
            // A deleted folder must not block the way back to the ones before it.
            if error as? RemoteFileError == .notFound { trail.removeAll { $0 == target } }
            // Keep a folder that is already on screen and explain in an alert.
            if folder == nil {
                problem = Problem(error, on: hostName)
            } else {
                notice = Problem(error, on: hostName)
            }
        }
        isLoading = false
    }

    /// Whether a link leads to a folder is known only after trying.
    func isFolder(_ link: RemoteFile) async -> Bool {
        guard let system = try? await fileSystem() else { return false }
        return (try? await system.contents(of: link.path)) != nil
    }

    /// Call ``closePreview()`` when the preview is no longer shown.
    func preview(
        _ file: RemoteFile,
        progress: @escaping @MainActor (Int64, Int64?) -> Void
    ) async throws -> FilePreview {
        do {
            let preview = try await reportProgress(to: progress) {
                try await FilePreview.load(file, from: fileSystem(), progress: $0)
            }
            if case .document(let copy) = preview {
                previewed = copy
                // The preview can be closed in the moment the copy is complete.
                if Task.isCancelled { closePreview() }
            }
            return preview
        } catch {
            forgetIfClosed(error)
            throw error
        }
    }

    func closePreview() {
        previewed = nil
    }

    // MARK: Changing

    func createFolder(named name: String) async {
        await change { system, folder in
            try await system.createFolder(
                at: FileNames.path(for: name, in: folder, on: self.runner.host.platform)
            )
        }
    }

    func rename(_ file: RemoteFile, to name: String) async {
        guard name != file.path.name else { return }
        await change { system, _ in
            guard let parent = file.path.parent else { throw RemoteFileError.notFound }
            try await system.move(
                file.path,
                to: FileNames.path(for: name, in: parent, on: self.runner.host.platform)
            )
        }
    }

    func delete(_ file: RemoteFile) async {
        await change { system, _ in try await system.delete(file) }
    }

    private func change(_ work: (any RemoteFileSystem, RemotePath) async throws -> Void) async {
        guard let folder else { return }
        do {
            try await work(fileSystem(), folder)
        } catch {
            forgetIfClosed(error)
            notice = Problem(error, on: hostName)
            return
        }
        if self.folder == folder { await refresh() }
    }

    // MARK: Transfers

    func download(_ file: RemoteFile) {
        let name = DisplayText.line(file.path.name)
        startTransfer(Transfer(name: name, direction: .download, total: file.size)) { model, system in
            model.downloaded = try await model.showProgress {
                try await FileTransfer.download(file, from: system, progress: $0)
            }
        }
    }

    /// Sends the files one after another to the folder that is open now.
    func upload(_ items: [UploadItem]) {
        guard let folder, !items.isEmpty else { return }
        let new = Transfer(name: "", direction: .upload, count: items.count)
        startTransfer(new) { model, system in
            // Files that arrived before a problem should show up too.
            defer {
                if model.folder == folder { Task { await model.refresh() } }
            }
            var choice: UploadChoice?
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                model.transfer = Transfer(
                    name: "",
                    direction: .upload,
                    position: index + 1,
                    count: items.count
                )
                try await item.open { source in
                    try await model.upload(
                        source,
                        to: folder,
                        on: system,
                        isLast: index == items.count - 1,
                        choice: &choice
                    )
                }
            }
        }
    }

    /// - Parameter choice: What the owner chose for an earlier file.
    private func upload(
        _ source: URL,
        to folder: RemotePath,
        on system: any RemoteFileSystem,
        isLast: Bool,
        choice: inout UploadChoice?
    ) async throws {
        let platform = runner.host.platform
        let name = source.lastPathComponent
        transfer?.name = DisplayText.line(name)
        var destination = try FileNames.path(for: name, in: folder, on: platform)
        var replaced: RemoteFile?

        let contents = try await system.contents(of: folder)
        func present(_ name: String) -> RemoteFile? {
            contents.first {
                // Linux tells `a` and `A` apart. The others don't by default.
                platform == .linux
                    ? $0.path.name == name : $0.path.name.caseInsensitiveCompare(name) == .orderedSame
            }
        }
        if let taken = present(name) {
            let canReplace = taken.kind == .file || taken.kind == .link
            if choice == nil || (choice == .replace && !canReplace) {
                choice = try await ask(about: name, canReplace: canReplace, isForAll: !isLast)
            }
            switch choice {
            case .replace: replaced = taken
            case .keepBoth:
                let free = FileNames.free(name) { present($0) != nil }
                destination = try FileNames.path(for: free, in: folder, on: platform)
            case .skip, nil: return
            }
        }
        try await showProgress { [destination, replaced] in
            try await FileTransfer.upload(
                source,
                to: destination,
                replacing: replaced,
                on: system,
                progress: $0
            )
        }
    }

    private func ask(about name: String, canReplace: Bool, isForAll: Bool) async throws -> UploadChoice {
        let (answers, continuation) = AsyncStream<UploadChoice>.makeStream()
        conflict = UploadConflict(
            name: DisplayText.line(name, limit: 120),
            canReplace: canReplace,
            isForAll: isForAll
        ) { continuation.yield($0) }
        defer { conflict = nil }
        for await answer in answers { return answer }
        throw CancellationError()
    }

    func cancelTransfer() {
        transferTask?.cancel()
    }

    private func startTransfer(
        _ new: Transfer,
        _ work: @escaping @MainActor (FilesModel, any RemoteFileSystem) async throws -> Void
    ) {
        guard transfer == nil else { return }
        transfer = new
        transferTask = Task {
            do {
                try await work(self, fileSystem())
            } catch {
                forgetIfClosed(error)
                if !Task.isCancelled { notice = Problem(error, on: hostName) }
            }
            transfer = nil
        }
    }

    private func showProgress<Value: Sendable>(
        of work: (@escaping TransferProgress) async throws -> Value
    ) async throws -> Value {
        try await reportProgress(
            to: { completed, total in
                self.transfer?.completed = completed
                if let total { self.transfer?.total = total }
            },
            during: work
        )
    }

    /// Passes on only the newest report, so a fast transfer can't flood the screen with updates.
    private func reportProgress<Value: Sendable>(
        to update: @escaping @MainActor (Int64, Int64?) -> Void,
        during work: (@escaping TransferProgress) async throws -> Value
    ) async throws -> Value {
        let (reports, continuation) = AsyncStream<(Int64, Int64?)>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let reading = Task {
            for await (completed, total) in reports {
                update(completed, total)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        let result: Result<Value, any Error>
        do {
            result = .success(try await work { continuation.yield(($0, $1)) })
        } catch {
            result = .failure(error)
        }
        continuation.finish()
        reading.cancel()
        await reading.value
        return try result.get()
    }

    // MARK: The file connection

    /// Ends the transfer and closes the file connection. The session itself stays open for other features.
    func close() {
        loadID += 1
        downloaded = nil
        closePreview()
        thumbnails.removeAll()
        let running = transferTask
        running?.cancel()
        let ended = opening
        opening = nil
        Task {
            await running?.value
            // A download can finish in the same moment.
            downloaded = nil
            try? await ended?.value.close()
        }
    }

    private func fileSystem() async throws -> any RemoteFileSystem {
        if let opening { return try await opening.value }
        let attempt = Task { [runner] in
            try await runner.connector.connect(to: runner.host).openFiles()
        }
        opening = attempt
        do {
            return try await attempt.value
        } catch {
            if opening == attempt { opening = nil }
            throw error
        }
    }

    /// Lets the next attempt connect again after the connection was lost.
    private func forgetIfClosed(_ error: any Error) {
        guard error is HostConnectionError, let ended = opening else { return }
        opening = nil
        Task { try? await ended.value.close() }
    }
}
