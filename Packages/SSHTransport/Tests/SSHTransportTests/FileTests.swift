import Foundation
import NIOCore
import PluggedInCore
import Synchronization
import Testing

@testable import SSHTransport

@Suite(.timeLimit(.minutes(1)))
struct FileTests {
    private let folder: TemporaryFolder
    private let remote: URL
    private let local: URL

    init() throws {
        folder = try TemporaryFolder()
        remote = folder.url.appending(path: "remote")
        local = folder.url.appending(path: "local")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
    }

    @Test func readsTheHomeFolderOfAWindowsComputer() async throws {
        let (server, files) = try await open()
        defer { server.stop() }
        #expect(try await files.homeDirectory().description == "/C:/Users/ana")
    }

    @Test func listsEveryKind() async throws {
        for number in 0..<120 { try Data("x".utf8).write(to: remote.appending(path: "file \(number)")) }
        try FileManager.default.createDirectory(
            at: remote.appending(path: "folder"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: remote.appending(path: "link"),
            withDestinationURL: remote.appending(path: "folder")
        )
        let (server, files) = try await open()
        defer { server.stop() }
        let contents = try await files.contents(of: .root)
        let kinds = Dictionary(uniqueKeysWithValues: contents.map { ($0.path.name, $0.kind) })
        #expect(kinds.count == 122)
        #expect(kinds["folder"] == .folder)
        #expect(kinds["link"] == .link)
        #expect(kinds["file 7"] == .file)
        #expect(contents.first { $0.path.name == "file 7" }?.size == 1)
        await #expect(throws: RemoteFileError.notFound) { try await files.contents(of: path("/missing")) }
    }

    @Test(arguments: [0, 1, 32 * 1024, 32 * 1024 + 1, 5 * 1024 * 1024 + 3])
    func uploadsAndDownloads(size: Int) async throws {
        let data = randomData(size)
        let source = folder.url.appending(path: "source")
        try data.write(to: source)
        let (server, files) = try await open()
        defer { server.stop() }

        let progress = Mutex<[Int64]>([])
        try await files.upload(source, to: path("/copy")) { completed, total in
            #expect(total == Int64(size))
            progress.withLock { $0.append(completed) }
        }
        #expect(try Data(contentsOf: remote.appending(path: "copy")) == data)
        #expect((progress.withLock { $0.last } ?? 0) == Int64(size))
        #expect(progress.withLock { $0 == $0.sorted() })

        try await files.download(path("/copy"), to: local) { _, _ in }
        #expect(try Data(contentsOf: local) == data)
        #expect(try await files.read(path("/copy"), maximumBytes: 40_000) == data.prefix(40_000))
    }

    @Test func putsShortAnswersBackTogether() async throws {
        let data = randomData(100_000)
        let (server, files) = try await open { packet in
            var packet = packet
            guard let type = packet.readInteger(as: UInt8.self), type == 5 || type == 3 || type == 17,
                let id = packet.readInteger(as: UInt32.self)
            else { return nil }
            switch type {
            case 3: return [reply(102, id) { $0.writeText("h") }]
            case 17:
                return [
                    reply(105, id) {
                        $0.writeInteger(UInt32(1))
                        $0.writeInteger(UInt64(50_000))
                    }
                ]
            default:
                _ = packet.readLengthPrefixedSlice(as: UInt32.self)
                let offset = Int(packet.readInteger(as: UInt64.self) ?? 0)
                let length = Int(packet.readInteger(as: UInt32.self) ?? 0)
                guard offset < data.count else {
                    return [TestSFTPServer.packet(TestSFTPServer.status(id, 1))]
                }
                let part = data[offset..<min(offset + min(7001, length), data.count)]
                return [
                    reply(103, id) {
                        $0.writeInteger(UInt32(part.count))
                        $0.writeBytes(part)
                    }
                ]
            }
        }
        defer { server.stop() }
        #expect(try await files.read(path("/grown"), maximumBytes: .max) == data)
    }

    @Test func onlyTheOwnerCanOpenAnUploadUntilItIsComplete() async throws {
        try randomData(4 * 1024 * 1024).write(to: local)
        let (server, files) = try await open()
        defer { server.stop() }
        let copy = remote.appending(path: "copy").path
        let during = Mutex<Set<Int>>([])
        try await files.upload(local, to: path("/copy"), permissions: 0o640) { completed, total in
            guard completed < total ?? 0 else { return }
            let mode = try? FileManager.default.attributesOfItem(atPath: copy)[.posixPermissions] as? Int
            during.withLock { _ = $0.insert(mode ?? -1) }
        }
        #expect(during.withLock { $0 } == [0o600])
        #expect(try await files.contents(of: .root).map(\.permissions) == [0o640])
    }

    @Test func stopsADownloadThatIsLargerThanAllowed() async throws {
        try randomData(300_000).write(to: remote.appending(path: "big"))
        let (server, files) = try await open()
        defer { server.stop() }
        await #expect(throws: RemoteFileError.self) {
            try await files.download(path("/big"), to: local, maximumBytes: 299_999) { _, _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: local.path))
        try await files.download(path("/big"), to: local, maximumBytes: 300_000) { _, _ in }
        #expect(FileManager.default.fileExists(atPath: local.path))
    }

    @Test func stopsADownloadThatNeverEnds() async throws {
        let part = ByteBuffer(repeating: 0, count: 32 * 1024)
        let (server, files) = try await open { packet in
            var packet = packet
            guard let type = packet.readInteger(as: UInt8.self), type == 5,
                let id = packet.readInteger(as: UInt32.self)
            else { return nil }
            return [
                reply(103, id) {
                    $0.writeInteger(UInt32(part.readableBytes))
                    $0.writeImmutableBuffer(part)
                }
            ]
        }
        defer { server.stop() }
        try Data("x".utf8).write(to: remote.appending(path: "endless"))
        await #expect(throws: RemoteFileError.self) {
            try await files.download(path("/endless"), to: local) { _, _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: local.path))
    }

    @Test func neverOverwrites() async throws {
        let old = Data("old".utf8)
        for name in ["a", "b"] { try old.write(to: remote.appending(path: name)) }
        try old.write(to: local)
        let (server, files) = try await open()
        defer { server.stop() }

        await #expect(throws: RemoteFileError.alreadyExists) {
            try await files.upload(local, to: path("/a")) { _, _ in }
        }
        await #expect(throws: RemoteFileError.alreadyExists) {
            try await files.move(path("/a"), to: path("/b"))
        }
        await #expect(throws: RemoteFileError.alreadyExists) { try await files.createFolder(at: path("/a")) }
        await #expect(throws: CocoaError.self) { try await files.download(path("/a"), to: local) { _, _ in } }
        #expect(try Data(contentsOf: local) == old)
        #expect(try Data(contentsOf: remote.appending(path: "a")) == old)
        #expect(try Data(contentsOf: remote.appending(path: "b")) == old)
    }

    @Test func movesAndCreatesFolders() async throws {
        try Data("x".utf8).write(to: remote.appending(path: "a"))
        let (server, files) = try await open()
        defer { server.stop() }
        try await files.createFolder(at: path("/new"))
        try await files.move(path("/a"), to: path("/new/b"))
        #expect(try await files.contents(of: path("/new")).map(\.path) == [path("/new/b")])
        await #expect(throws: RemoteFileError.notFound) { try await files.move(path("/a"), to: path("/c")) }
    }

    @Test func deletingALinkKeepsWhatItPointsTo() async throws {
        let target = remote.appending(path: "folder")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: remote.appending(path: "link"),
            withDestinationURL: target
        )
        let (server, files) = try await open()
        defer { server.stop() }

        // A link that an outdated listing still shows as a folder.
        await #expect(throws: RemoteFileError.self) {
            try await files.delete(RemoteFile(path: path("/link"), kind: .folder))
        }
        #expect(FileManager.default.fileExists(atPath: target.path))
        try await files.delete(RemoteFile(path: path("/link"), kind: .link))
        #expect(try await files.contents(of: .root).map(\.path.name) == ["folder"])
    }

    @Test func deletesOnlyEmptyFolders() async throws {
        let target = remote.appending(path: "folder")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data().write(to: target.appending(path: "file"))
        let (server, files) = try await open()
        defer { server.stop() }
        let file = RemoteFile(path: path("/folder"), kind: .folder)
        await #expect(throws: RemoteFileError.folderNotEmpty) { try await files.delete(file) }
        try await files.delete(RemoteFile(path: path("/folder/file"), kind: .file))
        try await files.delete(file)
        #expect(try await files.contents(of: .root).isEmpty)
    }

    @Test func aFailedDownloadLeavesNothing() async throws {
        try randomData(4 * 1024 * 1024).write(to: remote.appending(path: "big"))
        let (server, files) = try await open()
        defer { server.stop() }
        await #expect(throws: RemoteFileError.notFound) {
            try await files.download(path("/missing"), to: local) { _, _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: local.path))
        await #expect(throws: HostConnectionError.closed) {
            try await files.download(path("/big"), to: local) { completed, _ in
                if completed > 1_000_000 { server.dropConnections() }
            }
        }
        #expect(!FileManager.default.fileExists(atPath: local.path))
    }

    @Test func cancellingATransferLeavesNothing() async throws {
        let source = folder.url.appending(path: "source")
        try randomData(8 * 1024 * 1024).write(to: source)
        let (server, files) = try await open()
        defer { server.stop() }

        let upload = Task {
            try await files.upload(source, to: path("/big")) { _, _ in withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await upload.value }
        let remains = remote.appending(path: "big").path
        #expect(await eventually { !FileManager.default.fileExists(atPath: remains) })

        try FileManager.default.copyItem(at: source, to: remote.appending(path: "other"))
        let download = Task {
            try await files.download(path("/other"), to: local) { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await download.value }
        #expect(!FileManager.default.fileExists(atPath: local.path))
        #expect(try await files.contents(of: .root).count == 1, "The session must stay usable")
    }

    @Test func doesNotOpenAPipe() async throws {
        #expect(mkfifo(remote.appending(path: "pipe").path, 0o600) == 0)
        let (server, files) = try await open()
        defer { server.stop() }
        await #expect(throws: RemoteFileError.self) { try await files.read(path("/pipe"), maximumBytes: 10) }
    }

    @Test func skipsHostileNames() async throws {
        let names: [[UInt8]] = [
            Array("..".utf8), Array("../../etc/passwd".utf8), Array("a/b".utf8), Array("nul\0".utf8), [],
            [0xFF, 0xFE],
            Array(repeating: 0x61, count: 5000), Array("good".utf8),
        ]
        let hasListed = Mutex(false)
        let (server, files) = try await open { packet in
            var packet = packet
            guard let type = packet.readInteger(as: UInt8.self), let id = packet.readInteger(as: UInt32.self)
            else {
                return nil
            }
            switch type {
            case 11: return [reply(102, id) { $0.writeText("h") }]
            case 12:
                let isFirst = hasListed.withLock { listed in
                    defer { listed = true }
                    return !listed
                }
                guard isFirst else { return [TestSFTPServer.packet(TestSFTPServer.status(id, 1))] }
                return [
                    reply(104, id) {
                        $0.writeInteger(UInt32(names.count))
                        for name in names {
                            $0.writeInteger(UInt32(name.count))
                            $0.writeBytes(name)
                            $0.writeText("")
                            $0.writeInteger(UInt32(0))
                        }
                    }
                ]
            default: return nil
            }
        }
        defer { server.stop() }
        #expect(try await files.contents(of: .root).map(\.path.description) == ["/good"])
    }

    @Test(arguments: MalformedAnswer.allCases)
    func aMalformedAnswerEndsTheChannelOnly(answer: MalformedAnswer) async throws {
        let (server, files) = try await open { packet in
            packet.getInteger(at: packet.readerIndex, as: UInt8.self) == 1 ? nil : [answer.bytes(for: packet)]
        }
        defer { server.stop() }
        await #expect(throws: HostConnectionError.closed) { try await files.homeDirectory() }
        await #expect(throws: HostConnectionError.closed) { try await files.homeDirectory() }
    }

    @Test func closingFailsWhatIsStillWaiting() async throws {
        let (server, files) = try await open { packet in
            packet.getInteger(at: packet.readerIndex, as: UInt8.self) == 1 ? nil : []
        }
        defer { server.stop() }
        let waiting = Task { try await files.homeDirectory() }
        try await Task.sleep(for: .milliseconds(100))
        await files.close()
        await #expect(throws: HostConnectionError.closed) { try await waiting.value }
    }

    private func open(
        answering: (@Sendable (ByteBuffer) -> [ByteBuffer]?)? = nil
    ) async throws -> (TestSSHServer, any RemoteFileSystem) {
        let phone = try await PairedPhone(.init(sftp: answering, sftpRoot: remote))
        return (phone.server, try await phone.connect().openFiles())
    }
}

enum MalformedAnswer: CaseIterable {
    case hugeLength, zeroLength, tooShort, unknownRequest, unknownType, truncatedNames, hugeCount, longHandle

    func bytes(for packet: ByteBuffer) -> ByteBuffer {
        let id = packet.getInteger(at: packet.readerIndex + 1, as: UInt32.self) ?? 0
        return switch self {
        case .hugeLength: ByteBuffer(integer: UInt32.max)
        case .zeroLength: ByteBuffer(integer: UInt32(0))
        case .tooShort: TestSFTPServer.packet(ByteBuffer(integer: UInt8(101)))
        case .unknownRequest: TestSFTPServer.packet(TestSFTPServer.status(id &+ 99, 0))
        case .unknownType: reply(77, id) { _ in }
        case .truncatedNames: reply(104, id) { $0.writeInteger(UInt32(3)) }
        case .hugeCount: reply(104, id) { $0.writeInteger(UInt32.max) }
        case .longHandle:
            reply(102, id) { $0.writeText(String(repeating: "h", count: 257)) }
        }
    }
}

struct SFTPMessageTests {
    @Test func survivesRandomBytes() {
        for _ in 0..<50_000 {
            for type in UInt8(100)...106 {
                var body = ByteBuffer(bytes: randomData(Int.random(in: 0...80)))
                // Small numbers get further into the parser than random ones.
                if Bool.random() { body.setInteger(UInt32.random(in: 0...12), at: 0) }
                _ = SFTPResponse(type: type, body: &body)
            }
        }
    }

    @Test func readsEveryAttribute() throws {
        var buffer = ByteBuffer(integer: UInt32(0x8000_000F))
        buffer.writeInteger(UInt64.max)
        buffer.writeInteger(UInt64(501))
        buffer.writeInteger(UInt32(0o100644))
        buffer.writeInteger(UInt32(1))
        buffer.writeInteger(UInt32(2))
        buffer.writeInteger(UInt32(1))
        buffer.writeText("name")
        buffer.writeText("value")
        let attributes = try #require(SFTPAttributes(from: &buffer))
        #expect(attributes.size == .max)
        #expect(attributes.permissions == 0o100644)
        #expect(attributes.modified == 2)
        #expect(buffer.readableBytes == 0)
    }
}

private func reply(_ type: UInt8, _ id: UInt32, _ write: (inout ByteBuffer) -> Void) -> ByteBuffer {
    TestSFTPServer.packet(TestSFTPServer.body(type, id, write))
}

private func path(_ text: String) -> RemotePath {
    guard let path = RemotePath(text) else { preconditionFailure("Invalid path") }
    return path
}
