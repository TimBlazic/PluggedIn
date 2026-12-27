import Foundation
import NIOCore
import NIOFoundationCompat
import NIOSSH
import PluggedInCore

struct SFTPFileSystem: RemoteFileSystem {
    private enum Limit {
        /// The amount every server accepts in one request.
        static let chunk = 32 * 1024
        /// How many reads or writes are on their way at once. Together they hold 2 MiB.
        static let requests = 64
        static let folderEntries = 100_000
        static let nameBytes = 1024
        /// How much a file may grow during a download, so that a computer can't fill the phone with one that
        /// never ends.
        static let growth: Int64 = 100 * 1024 * 1024
    }

    private let channel: any Channel
    private let platform: HostPlatform

    static func open(over connection: SSHConnection, platform: HostPlatform) async throws -> SFTPFileSystem {
        let started = Deferred<Void>()
        let channel = try await connection.openChannel(autoRead: true) { [SFTPHandler(started: started)] }
        channel.request(SSHChannelRequestEvent.SubsystemRequest(subsystem: "sftp", wantReply: true))
        do {
            try await started.value(within: connection.timing.channelLimit, on: channel.eventLoop)
        } catch {
            channel.close(promise: nil)
            throw error
        }
        return SFTPFileSystem(channel: channel, platform: platform)
    }

    func homeDirectory() async throws -> RemotePath {
        let answer = try await response(to: .resolvePath("."))
        guard case .names(let names) = answer else { throw Self.error(for: answer) }
        guard names.count == 1, let path = names[0].text.flatMap(RemotePath.init) else {
            throw Self.unexpectedAnswer
        }
        return path
    }

    func contents(of folder: RemotePath) async throws -> [RemoteFile] {
        let handle = try await openHandle(.openFolder(folder.description))
        defer { closeWithoutWaiting(handle) }

        var files: [RemoteFile] = []
        var count = 0
        while let names = try await nextNames(in: handle) {
            for name in names {
                guard let text = name.text, text.utf8.count <= Limit.nameBytes,
                    let path = folder.appending(text)
                else { continue }
                files.append(RemoteFile(path: path, attributes: name.attributes, platform: platform))
            }
            count += names.count
            guard count <= Limit.folderEntries else {
                throw RemoteFileError.failed(message: "This folder has too many files to show.")
            }
        }
        return files
    }

    func read(_ file: RemotePath, maximumBytes: Int) async throws -> Data {
        var data = Data()
        guard maximumBytes > 0 else { return data }
        try await readChunks(of: file, limit: UInt64(maximumBytes)) { chunk, _ in
            data.append(contentsOf: chunk.readableBytesView)
        }
        return data
    }

    func download(
        _ file: RemotePath,
        to destination: URL,
        maximumBytes: Int64?,
        progress: @escaping TransferProgress
    ) async throws {
        try Data().write(to: destination, options: .withoutOverwriting)
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            var completed: Int64 = 0
            try await readChunks(of: file) { chunk, total in
                completed += Int64(chunk.readableBytes)
                let grown = min(total ?? 0, .max - Limit.growth) + Limit.growth
                guard completed <= min(maximumBytes ?? .max, grown) else {
                    throw RemoteFileError.failed(
                        message: "The file is larger than the computer first said. The download was stopped."
                    )
                }
                try output.write(contentsOf: Data(buffer: chunk))
                progress(completed, total)
            }
            try output.close()
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func upload(
        _ source: URL,
        to destination: RemotePath,
        permissions: UInt16?,
        progress: @escaping TransferProgress
    ) async throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let total = Int64(try input.seekToEnd())
        try input.seek(toOffset: 0)
        var chunk = try input.read(upToCount: Limit.chunk)

        let handle = try await creating(destination) {
            try await openHandle(
                .open(destination.description, .createNew, permissions: permissions.map { _ in 0o600 })
            )
        }
        var isClosing = false
        do {
            var waiting = CircularBuffer<(count: Int, reply: Deferred<SFTPResponse>)>()
            var offset: UInt64 = 0
            var completed: Int64 = 0
            while true {
                while waiting.count < Limit.requests, let data = chunk, !data.isEmpty {
                    let reply = send(.write(handle, offset: offset, ByteBuffer(data: data)))
                    waiting.append((data.count, reply))
                    offset += UInt64(data.count)
                    chunk = try input.read(upToCount: Limit.chunk)
                }
                guard let oldest = waiting.popFirst() else { break }
                try Self.requireSuccess(try await oldest.reply.value())
                completed += Int64(oldest.count)
                progress(completed, total)
            }
            if let permissions {
                // Some drives have no permissions. Elsewhere, a refusal leaves the file to its owner alone.
                _ = try await response(to: .setPermissions(handle, permissions))
            }
            // Some systems report a full disk only now.
            isClosing = true
            try await perform(.close(handle))
        } catch {
            // Servers reuse handles, so closing twice could close another file.
            if !isClosing { closeWithoutWaiting(handle) }
            // Opening it succeeded only because it didn't exist, so this is always our own partial file.
            _ = send(.removeFile(destination.description))
            throw error
        }
    }

    func createFolder(at path: RemotePath) async throws {
        try await creating(path) { try await perform(.createFolder(path.description)) }
    }

    func move(_ source: RemotePath, to destination: RemotePath) async throws {
        // OpenSSH refuses to replace a file, but other servers may not.
        guard try await !exists(destination) else { throw RemoteFileError.alreadyExists }
        try await creating(destination) {
            try await perform(.rename(source.description, destination.description))
        }
    }

    func delete(_ file: RemoteFile) async throws {
        // Neither request follows a link, and each fails if the path has meanwhile become the other kind.
        guard file.kind == .folder else {
            return try await perform(.removeFile(file.path.description))
        }
        do {
            try await perform(.removeFolder(file.path.description))
        } catch let error as RemoteFileError {
            if case .failed = error, let files = try? await contents(of: file.path), !files.isEmpty {
                throw RemoteFileError.folderNotEmpty
            }
            throw error
        }
    }

    func close() async {
        channel.close(promise: nil)
    }
}

extension SFTPFileSystem {
    /// Reads a file in order while requesting several parts ahead.
    private func readChunks(
        of file: RemotePath,
        limit: UInt64 = .max,
        receive: (_ chunk: ByteBuffer, _ total: Int64?) throws -> Void
    ) async throws {
        let answer = try await response(to: .attributes(file.description))
        guard case .attributes(let attributes) = answer else { throw Self.error(for: answer) }
        // Opening something like a named pipe would block the server until somebody writes to it.
        guard attributes.kind == nil || attributes.kind == .file else {
            throw RemoteFileError.failed(message: "This isn’t a file.")
        }
        let total = attributes.size.flatMap(Int64.init(exactly:))
        let handle = try await openHandle(.open(file.description, .read))
        defer { closeWithoutWaiting(handle) }

        typealias Part = (offset: UInt64, length: Int, reply: Deferred<SFTPResponse>)
        func request(_ offset: UInt64, _ length: Int) -> Part {
            (offset, length, send(.read(handle, offset: offset, length: UInt32(length))))
        }

        var waiting = CircularBuffer<Part>()
        var next: UInt64 = 0
        while true {
            // Past the expected end, one request at a time is enough to see whether the file has grown.
            while next < limit,
                waiting.isEmpty || (waiting.count < Limit.requests && next < attributes.size ?? .max)
            {
                let length = Int(min(UInt64(Limit.chunk), limit - next))
                waiting.append(request(next, length))
                next += UInt64(length)
            }
            guard let part = waiting.popFirst() else { return }

            switch try await part.reply.value() {
            case .data(let chunk):
                guard (1...part.length).contains(chunk.readableBytes) else { throw Self.unexpectedAnswer }
                try receive(chunk, total)
                let missing = part.length - chunk.readableBytes
                if missing > 0 {
                    waiting.prepend(request(part.offset + UInt64(chunk.readableBytes), missing))
                }
            case .status(.endOfFile, _):
                return
            case let other:
                throw Self.error(for: other)
            }
        }
    }

    /// Returns `nil` after the last names.
    private func nextNames(in handle: ByteBuffer) async throws -> [SFTPName]? {
        switch try await response(to: .readFolder(handle)) {
        case .names(let names) where !names.isEmpty: return names
        case .status(.endOfFile, _): return nil
        case let other: throw Self.error(for: other)
        }
    }

    /// Explains a failed attempt to create something. Servers report an existing file as a general failure.
    private func creating<Result>(
        _ path: RemotePath,
        _ operation: () async throws -> Result
    ) async throws -> Result {
        do {
            return try await operation()
        } catch let error as RemoteFileError {
            if case .failed = error, (try? await exists(path)) == true { throw RemoteFileError.alreadyExists }
            throw error
        }
    }

    private func exists(_ path: RemotePath) async throws -> Bool {
        switch try await response(to: .linkAttributes(path.description)) {
        case .attributes: true
        case .status(.noSuchFile, _): false
        case let other: throw Self.error(for: other)
        }
    }

    private func openHandle(_ request: SFTPRequest) async throws -> ByteBuffer {
        switch try await response(to: request) {
        case .handle(let handle): handle
        case let other: throw Self.error(for: other)
        }
    }

    private func perform(_ request: SFTPRequest) async throws {
        try Self.requireSuccess(try await response(to: request))
    }

    /// Also works in a cancelled task, which can no longer wait for the reply.
    private func closeWithoutWaiting(_ handle: ByteBuffer) {
        _ = send(.close(handle))
    }

    private func response(to request: SFTPRequest) async throws -> SFTPResponse {
        try await send(request).value()
    }

    private func send(_ request: SFTPRequest) -> Deferred<SFTPResponse> {
        let reply = Deferred<SFTPResponse>()
        channel.eventLoop.execute { [channel] in
            guard let handler = try? channel.pipeline.syncOperations.handler(type: SFTPHandler.self) else {
                reply.resolve(.failure(HostConnectionError.closed))
                return
            }
            handler.send(request, reply: reply)
        }
        return reply
    }
}

extension SFTPFileSystem {
    private static let unexpectedAnswer = RemoteFileError.failed(
        message: "The computer sent an unexpected answer."
    )

    private static func requireSuccess(_ response: SFTPResponse) throws {
        guard case .status(.ok, _) = response else { throw error(for: response) }
    }

    private static func error(for response: SFTPResponse) -> RemoteFileError {
        guard case .status(let status, let message) = response else { return unexpectedAnswer }
        switch status {
        case .noSuchFile: return .notFound
        case .permissionDenied: return .permissionDenied
        case .ok, .endOfFile: return unexpectedAnswer
        default: return .failed(message: readable(message))
        }
    }

    /// The text comes from the computer, so it may contain anything.
    private static func readable(_ message: String) -> String {
        let hidden = CharacterSet.controlCharacters.union(.newlines)
        let visible = String(message.unicodeScalars.filter { !hidden.contains($0) }.prefix(200))
        return visible.isEmpty ? "The computer couldn’t do this." : visible
    }
}

extension SFTPAttributes {
    /// `nil` if the server didn't say.
    fileprivate var kind: RemoteFile.Kind? {
        guard let permissions, permissions & 0o170000 != 0 else { return nil }
        return switch permissions & 0o170000 {
        case 0o100000: .file
        case 0o040000: .folder
        case 0o120000: .link
        default: .other
        }
    }
}

extension RemoteFile {
    fileprivate init(path: RemotePath, attributes: SFTPAttributes, platform: HostPlatform) {
        self.init(
            path: path,
            kind: attributes.kind ?? .other,
            size: attributes.size.flatMap(Int64.init(exactly:)),
            modified: attributes.modified.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            permissions: platform == .windows ? nil : attributes.permissions.map { UInt16($0 & 0o777) }
        )
    }
}
