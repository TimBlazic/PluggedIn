import Foundation
import PluggedInCore
import Synchronization
import Testing
import UIKit

@testable import ManageFeature

/// Passes everything to a real in-memory system, except what a test replaces.
private struct FileSystemStub: RemoteFileSystem {
    var base = InMemoryFileSystem()
    var onUpload: @Sendable () async throws -> Void = {}
    var onPermissions: @Sendable (UInt16?) -> Void = { _ in }
    var onMove: @Sendable (_ source: RemotePath, _ destination: RemotePath) throws -> Void = { _, _ in }

    func homeDirectory() async throws -> RemotePath { await base.homeDirectory() }
    func contents(of folder: RemotePath) async throws -> [RemoteFile] { try await base.contents(of: folder) }
    func read(_ file: RemotePath, maximumBytes: Int) async throws -> Data {
        try await base.read(file, maximumBytes: maximumBytes)
    }
    func download(
        _ file: RemotePath,
        to url: URL,
        maximumBytes: Int64?,
        progress: @escaping TransferProgress
    ) async throws {
        try await base.download(file, to: url, maximumBytes: maximumBytes, progress: progress)
    }
    func upload(
        _ source: URL,
        to path: RemotePath,
        permissions: UInt16?,
        progress: @escaping TransferProgress
    ) async throws {
        onPermissions(permissions)
        try await base.upload(source, to: path, permissions: permissions, progress: progress)
        try await onUpload()
    }
    func createFolder(at path: RemotePath) async throws { try await base.createFolder(at: path) }
    func move(_ source: RemotePath, to path: RemotePath) async throws {
        try onMove(source, path)
        try await base.move(source, to: path)
    }
    func delete(_ file: RemoteFile) async throws { try await base.delete(file) }
    func close() async {}
}

private struct FileConnector: HostConnecting {
    let files: any RemoteFileSystem

    func connect(to host: Host) async throws -> any HostSession { Session(files: files) }

    struct Session: HostSession {
        let files: any RemoteFileSystem
        func run(_ command: RemoteCommand) async throws -> CommandResult { throw NotAvailableError() }
        func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel {
            throw NotAvailableError()
        }
        func openTunnel(to port: NetworkPort) async throws -> any Tunnel { throw NotAvailableError() }
        func openFiles() async throws -> any RemoteFileSystem { files }
        func waitUntilClosed() async {}
        func close() async { Issue.record("A feature must not close the shared session") }
    }
}

struct FileNamesTests {
    @Test(arguments: [
        ("report.pdf", "report.pdf"),
        ("../../Library/x", "_.._Library_x"),
        (#"C:\Windows\a.txt"#, "C__Windows_a.txt"),
        (".profile", "profile"),
        ("..", "Download"),
        ("\u{0}\u{1b}\n", "Download"),
        ("photo\u{202E}gpj.exe", "photogpj.exe"),
        ("Žiga šola.txt", "Žiga šola.txt"),
    ])
    func makesSafeLocalNames(_ name: String, _ expected: String) {
        #expect(FileNames.local(from: name) == expected)
    }

    @Test func shortensAndKeepsTheExtension() {
        let name = FileNames.local(from: String(repeating: "š", count: 5000) + ".pdf")
        #expect(name.utf8.count <= 200)
        #expect(name.hasSuffix("š.pdf"))
    }

    @Test func checksTypedNames() throws {
        let folder = try #require(RemotePath("/home/demo"))
        #expect(try FileNames.path(for: "a:b", in: folder, on: .linux).description == "/home/demo/a:b")
        for name in ["a:b", #"a\b"#, "a/b", "..", ""] {
            #expect(throws: ManageError.self) { try FileNames.path(for: name, in: folder, on: .windows) }
        }
    }
}

struct FilePreviewTests {
    @Test func copiesADocumentAndRemovesItAgain() async throws {
        let files = InMemoryFileSystem(files: ["a.PDF": "%PDF-1.4"])
        let path = try #require(RemotePath("/Users/demo/a.PDF"))
        let parent = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }

        let file = RemoteFile(path: path, kind: .file, size: 8)
        guard case .document(let copy) = try await FilePreview.load(file, from: files, into: parent) else {
            Issue.record("Expected a document")
            return
        }
        #expect(try Data(contentsOf: copy.url) == Data("%PDF-1.4".utf8))
        #expect(copy.url.lastPathComponent == "a.PDF")
        copy.discard()
        #expect(try FileManager.default.contentsOfDirectory(atPath: parent.path).isEmpty)

        let large = RemoteFile(path: path, kind: .file, size: 1 << 40)
        await #expect(throws: ManageError.self) {
            try await FilePreview.load(large, from: files, into: parent)
        }
    }

    @Test(arguments: [
        ("a.pdf", true), ("a.docx", true), ("a.xlsx", true), ("a.pages", true), ("a.mov", true),
        ("a.mp3", true), ("a.html", false), ("a.svg", false), ("a.zip", false), ("a", false),
    ])
    func leavesOnlyCommonDocumentsToTheSystem(_ name: String, _ isDocument: Bool) {
        #expect(FilePreview.isDocument(name) == isDocument)
    }

    private func preview(_ bytes: Data) throws -> (String, Bool) {
        guard case .text(let text, let isCut) = try FilePreview.text(from: bytes) else { return ("", false) }
        return (text, isCut)
    }

    @Test func cutsBetweenCharacters() throws {
        let (text, isCut) = try preview(Data(("a" + String(repeating: "š", count: 40_000)).utf8))
        #expect(isCut)
        #expect(text.hasSuffix("š"))
        #expect(!text.contains("\u{FFFD}"))
    }

    @Test func readsOtherEncodings() throws {
        #expect(try preview(Data([0xFF, 0xFE, 0x61, 0x00])).0 == "a")
        #expect(try preview(Data([0x63, 0x61, 0x66, 0xE9])).0 == "café")
    }

    @Test func refusesBinaryFiles() {
        #expect(throws: ManageError.self) { try FilePreview.text(from: Data([0x7F, 0x45, 0x00, 0x01])) }
    }

    @Test func refusesABrokenPictureAndALargeOne() async throws {
        let files = InMemoryFileSystem(files: ["a.png": "not a picture"])
        let path = try #require(RemotePath("/Users/demo/a.png"))
        for size in [Int64(13), 1 << 40] {
            let file = RemoteFile(path: path, kind: .file, size: size)
            await #expect(throws: ManageError.self) { try await FilePreview.load(file, from: files) }
        }
    }
}

struct FileTransferTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func source() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "new.txt")
        try Data("new".utf8).write(to: url)
        return url
    }

    @Test func keepsADownloadUntilItIsDiscarded() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = try #require(RemotePath("/Users/demo/notes.txt"))
        let file = try await FileTransfer.download(
            RemoteFile(path: path, kind: .file),
            from: InMemoryFileSystem(),
            into: folder
        ) { _, _ in }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == "Hello")
        file.discard()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func removesTheFolderOfAFailedDownload() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = try #require(RemotePath("/Users/demo/missing.txt"))
        await #expect(throws: RemoteFileError.notFound) {
            try await FileTransfer.download(
                RemoteFile(path: path, kind: .file),
                from: InMemoryFileSystem(),
                into: folder
            ) { _, _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func neverReplacesAnExistingFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = InMemoryFileSystem()
        let path = try #require(RemotePath("/Users/demo/notes.txt"))
        await #expect(throws: RemoteFileError.alreadyExists) {
            try await FileTransfer.upload(source(), to: path, on: files) { _, _ in }
        }
        #expect(try await files.read(path, maximumBytes: 10) == Data("Hello".utf8))
        #expect(try await files.contents(of: #require(path.parent)).count == 1)
    }

    @Test(arguments: [(RemoteFile.Kind.file, 0o600 as UInt16?), (.link, nil)])
    func aNewFileKeepsThePermissionsOfTheOldOne(kind: RemoteFile.Kind, expected: UInt16?) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let asked = Mutex<[UInt16?]>([])
        let files = FileSystemStub(onPermissions: { value in asked.withLock { $0.append(value) } })
        let path = try #require(RemotePath("/Users/demo/notes.txt"))
        let old = RemoteFile(path: path, kind: kind, permissions: 0o600)
        try await FileTransfer.upload(source(), to: path, replacing: old, on: files) { _, _ in }
        #expect(asked.withLock { $0 } == [expected])
        #expect(try await files.read(path, maximumBytes: 10) == Data("new".utf8))
    }

    @Test func cleansUpACancelledUpload() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = InMemoryFileSystem()
        let (started, signal) = AsyncStream<Void>.makeStream()
        let files = FileSystemStub(base: base) {
            signal.yield()
            try await Task.sleep(for: .seconds(60))
        }
        let path = try #require(RemotePath("/Users/demo/new.txt"))
        let source = try source()
        let upload = Task { try await FileTransfer.upload(source, to: path, on: files) { _, _ in } }
        for await _ in started { break }
        upload.cancel()
        await #expect(throws: CancellationError.self) { try await upload.value }
        #expect(try await base.contents(of: #require(path.parent)).map(\.path.name) == ["notes.txt"])
    }
}

@MainActor
struct FilesModelTests {
    private func model(_ files: any RemoteFileSystem) -> FilesModel {
        FilesModel(runner: HostRunner(host: .mac, connector: FileConnector(files: files)))
    }

    @Test func goesBackTheWayItCame() async throws {
        let files = InMemoryFileSystem(folders: ["a"])
        let model = model(files)
        await model.start()
        let home = try #require(model.folder)
        let a = try #require(home.appending("a"))
        let b = try #require(a.appending("b"))
        try await files.createFolder(at: b)

        await model.show(a)
        await model.show(b)
        #expect(model.trail == [home, a])
        await model.refresh()
        #expect(model.trail == [home, a])
        await model.goBack()
        #expect(model.folder == a)
        await model.goBack()
        #expect(model.folder == home)
        #expect(model.trail.isEmpty)
        await model.goBack()
        #expect(model.folder == home)

        await model.show(home.parent)
        #expect(model.trail == [home])
        await model.show(home)
        #expect(model.trail.isEmpty)
    }

    @Test func aDeletedFolderDoesNotBlockTheWayBack() async throws {
        let files = InMemoryFileSystem(folders: ["a", "other"])
        let model = model(files)
        await model.start()
        let home = try #require(model.folder)
        let a = try #require(home.appending("a"))
        await model.show(a)
        await model.show(home.appending("other"))
        try await files.delete(RemoteFile(path: a, kind: .folder))
        await model.goBack()
        #expect(model.notice != nil)
        #expect(model.trail == [home])
        await model.goBack()
        #expect(model.folder == home)
    }

    @Test func searchesOneFolderAtATime() async throws {
        let model = model(InMemoryFileSystem(files: ["Budget.txt": "", ".budget": "", "notes.txt": ""]))
        await model.start()
        model.search = " budget "
        #expect(model.visible.map(\.path.name) == ["Budget.txt"])
        await model.refresh()
        #expect(model.search == " budget ")
        await model.show(try #require(model.parent))
        #expect(model.search.isEmpty)
    }

    @Test func browsesAndChanges() async throws {
        let model = model(InMemoryFileSystem(files: ["b.txt": "", ".hidden": "", "a.txt": ""]))
        await model.start()
        #expect(model.visible.map(\.path.name) == ["a.txt", "b.txt"])
        await model.createFolder(named: "z")
        #expect(model.visible.map(\.path.name) == ["z", "a.txt", "b.txt"])
        await model.rename(model.visible[1], to: "c.txt")
        #expect(model.visible.map(\.path.name) == ["z", "b.txt", "c.txt"])
        await model.delete(model.visible[1])
        model.showsHidden = true
        #expect(model.visible.map(\.path.name) == ["z", ".hidden", "c.txt"])
        #expect(model.notice == nil)
    }

    @Test func refusesNamesThatLeadElsewhere() async {
        let model = model(InMemoryFileSystem())
        await model.start()
        await model.createFolder(named: "../x")
        #expect(model.notice != nil)
        #expect(model.visible.count == 1)
    }

    @Test func keepsTheFolderWhenAnotherOneFails() async throws {
        let model = model(InMemoryFileSystem())
        await model.start()
        await model.show(RemotePath("/nowhere"))
        #expect(model.folder?.name == "demo")
        #expect(model.notice != nil)
        #expect(model.problem == nil)
    }

    @Test func leavingEndsATransferQuietly() async throws {
        let files = FileSystemStub { try await Task.sleep(for: .seconds(60)) }
        let source = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let model = model(files)
        await model.start()
        model.upload([.file(source)])
        #expect(model.transfer != nil)
        try await Task.sleep(for: .milliseconds(50))
        model.close()
        while model.transfer != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.notice == nil)
    }

    /// Makes a file on the phone for each name, with the name as its content.
    private func picked(_ names: [String]) throws -> (items: [UploadItem], folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let items = try names.map { name in
            let url = folder.appending(path: name)
            try Data("new \(name)".utf8).write(to: url)
            return UploadItem.file(url)
        }
        return (items, folder)
    }

    private func finish(_ model: FilesModel, answering choices: [UploadChoice]) async throws {
        var left = choices
        var answered: UUID?
        while model.transfer != nil {
            if let conflict = model.conflict, conflict.id != answered {
                answered = conflict.id
                conflict.answer(try #require(left.isEmpty ? nil : left.removeFirst()))
            }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(left.isEmpty)
    }

    private func texts(_ files: InMemoryFileSystem) async throws -> [String: String] {
        var result: [String: String] = [:]
        for file in try await files.contents(of: files.homeDirectory()) where file.kind == .file {
            let data = try await files.read(file.path, maximumBytes: 100)
            result[file.path.name] = String(decoding: data, as: UTF8.self)
        }
        return result
    }

    @Test(arguments: [
        (UploadChoice.replace, ["A.txt": "new A.txt", "b.txt": "new b.txt", "c.txt": "new c.txt"]),
        (
            .keepBoth,
            [
                "a.txt": "old", "a 2.txt": "old", "A 3.txt": "new A.txt", "b.txt": "old",
                "b 2.txt": "new b.txt", "c.txt": "new c.txt",
            ]
        ),
        (.skip, ["a.txt": "old", "b.txt": "old", "c.txt": "new c.txt"]),
    ])
    func asksOnceBeforeReplacing(choice: UploadChoice, expected: [String: String]) async throws {
        var present = ["a.txt": "old", "b.txt": "old"]
        if choice == .keepBoth { present["a 2.txt"] = "old" }
        let files = InMemoryFileSystem(files: present)
        let model = model(files)
        await model.start()
        let (items, folder) = try picked(["A.txt", "b.txt", "c.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upload(items)
        try await finish(model, answering: [choice])
        #expect(model.notice == nil)
        #expect(try await texts(files) == expected)
    }

    @Test func neverReplacesAFolder() async throws {
        let files = InMemoryFileSystem(files: ["a.txt": "old"])
        let model = model(files)
        await model.start()
        await model.createFolder(named: "b.txt")
        let (items, folder) = try picked(["a.txt", "b.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upload(items)
        try await finish(model, answering: [.replace, .keepBoth])
        #expect(try await texts(files) == ["a.txt": "new a.txt", "b 2.txt": "new b.txt"])
    }

    @Test func cancellingTheQuestionUploadsNothing() async throws {
        let files = InMemoryFileSystem(files: ["a.txt": "old"])
        let model = model(files)
        await model.start()
        let (items, folder) = try picked(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upload(items)
        while model.conflict == nil { try await Task.sleep(for: .milliseconds(2)) }
        model.cancelTransfer()
        while model.transfer != nil { try await Task.sleep(for: .milliseconds(2)) }
        #expect(model.conflict == nil)
        #expect(model.notice == nil)
        #expect(try await texts(files) == ["a.txt": "old"])
    }

    @Test func keepsTheOldFileWhenReplacingFails() async throws {
        let base = InMemoryFileSystem(files: ["a.txt": "old"])
        let files = FileSystemStub(base: base) { throw HostConnectionError.closed }
        let model = model(files)
        await model.start()
        let (items, folder) = try picked(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upload(items)
        try await finish(model, answering: [.replace])
        #expect(model.notice != nil)
        #expect(try await texts(base) == ["a.txt": "old"])
    }

    @Test func putsTheOldFileBackWhenTheNewOneCannotTakeItsPlace() async throws {
        let base = InMemoryFileSystem(files: ["a.txt": "old"])
        let files = FileSystemStub(
            base: base,
            onMove: { source, _ in
                if source.name.hasSuffix(".part") { throw RemoteFileError.permissionDenied }
            }
        )
        let model = model(files)
        await model.start()
        let (items, folder) = try picked(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upload(items)
        try await finish(model, answering: [.replace])
        #expect(model.notice != nil)
        #expect(try await texts(base) == ["a.txt": "old"])
    }
}
