import Foundation
import NIOCore

/// A small SFTP server for one folder, which clients see as `/`. Like OpenSSH, it reports an existing file
/// and a folder with files as a general failure.
final class TestSFTPServer {
    private let root: String
    private var received = ByteBuffer()
    private var files: [Int32: Bool] = [:]
    private var listings: [Int32: [String]] = [:]
    private var folders: [Int32: String] = [:]
    private var nextListing: Int32 = 100_000

    init(root: URL?) {
        self.root = root?.path ?? "/nonexistent"
    }

    deinit {
        for file in files.keys { Darwin.close(file) }
    }

    func receive(_ bytes: ByteBuffer, overriding answer: ((ByteBuffer) -> [ByteBuffer]?)?) -> [ByteBuffer] {
        received.writeImmutableBuffer(bytes)
        var replies: [ByteBuffer] = []
        while let packet = received.readLengthPrefixedSlice(as: UInt32.self) {
            replies += answer?(packet) ?? [Self.packet(reply(to: packet))]
        }
        return replies
    }

    static func packet(_ body: ByteBuffer) -> ByteBuffer {
        var packet = ByteBuffer(integer: UInt32(body.readableBytes))
        packet.writeImmutableBuffer(body)
        return packet
    }

    static func body(_ type: UInt8, _ id: UInt32, _ write: (inout ByteBuffer) -> Void = { _ in })
        -> ByteBuffer
    {
        var body = ByteBuffer(integer: type)
        body.writeInteger(id)
        write(&body)
        return body
    }

    static func status(_ id: UInt32, _ code: UInt32, _ message: String = "Failure") -> ByteBuffer {
        body(101, id) {
            $0.writeInteger(code)
            $0.writeText(message)
            $0.writeText("")
        }
    }

    private func reply(to packet: ByteBuffer) -> ByteBuffer {
        var packet = packet
        guard let type = packet.readInteger(as: UInt8.self), let id = packet.readInteger(as: UInt32.self)
        else {
            return Self.status(0, 5)
        }
        func path() -> String { root + packet.readText() }
        func handle() -> Int32 { Int32(packet.readText()) ?? -1 }
        func done(_ result: Int32) -> ByteBuffer { result == 0 ? Self.status(id, 0) : failure(id) }

        switch type {
        case 1: return Self.body(2, 3)
        case 3:
            let file = path()
            let flags = packet.readInteger(as: UInt32.self) ?? 0
            let hasPermissions = packet.readInteger(as: UInt32.self) == 0x4
            let mode = hasPermissions ? packet.readInteger(as: UInt32.self) ?? 0 : 0o644
            let descriptor = Darwin.open(
                file,
                flags == 1 ? O_RDONLY : O_WRONLY | O_CREAT | O_EXCL,
                mode_t(mode)
            )
            guard descriptor >= 0 else { return failure(id) }
            files[descriptor] = true
            return Self.body(102, id) { $0.writeText(String(descriptor)) }
        case 4:
            let number = handle()
            if folders.removeValue(forKey: number) != nil { return Self.status(id, 0) }
            files[number] = nil
            return done(Darwin.close(number))
        case 5:
            let number = handle()
            let offset = packet.readInteger(as: UInt64.self) ?? 0
            let length = Int(packet.readInteger(as: UInt32.self) ?? 0)
            var bytes = [UInt8](repeating: 0, count: length)
            let count = pread(number, &bytes, length, off_t(offset))
            guard count >= 0 else { return failure(id) }
            guard count > 0 else { return Self.status(id, 1) }
            return Self.body(103, id) {
                $0.writeInteger(UInt32(count))
                $0.writeBytes(bytes[..<count])
            }
        case 6:
            let number = handle()
            let offset = packet.readInteger(as: UInt64.self) ?? 0
            let bytes =
                packet.readLengthPrefixedSlice(as: UInt32.self).map { Array($0.readableBytesView) } ?? []
            return done(pwrite(number, bytes, bytes.count, off_t(offset)) == bytes.count ? 0 : -1)
        case 7, 17:
            guard let attributes = attributes(of: path(), following: type == 17) else { return failure(id) }
            return Self.body(105, id) { $0.writeImmutableBuffer(attributes) }
        case 10:
            let number = handle()
            guard packet.readInteger(as: UInt32.self) == 0x4, let mode = packet.readInteger(as: UInt32.self)
            else { return Self.status(id, 5) }
            return done(fchmod(number, mode_t(mode)))
        case 11:
            let folder = path()
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
                errno = ENOENT
                return failure(id)
            }
            nextListing += 1
            folders[nextListing] = folder
            listings[nextListing] = [".", ".."] + names
            return Self.body(102, id) { $0.writeText(String(nextListing)) }
        case 12:
            let number = handle()
            guard let folder = folders[number], let names = listings[number], !names.isEmpty else {
                return Self.status(id, 1)
            }
            listings[number] = Array(names.dropFirst(50))
            return Self.body(104, id) { body in
                body.writeInteger(UInt32(min(50, names.count)))
                for name in names.prefix(50) {
                    body.writeText(name)
                    body.writeText("long name")
                    body.writeImmutableBuffer(
                        attributes(of: folder + "/" + name, following: false)
                            ?? ByteBuffer(integer: UInt32(0))
                    )
                }
            }
        case 13: return done(unlink(path()))
        case 14: return done(mkdir(path(), 0o700))
        case 15: return done(rmdir(path()))
        case 16:
            return Self.body(104, id) {
                $0.writeInteger(UInt32(1))
                $0.writeText("/C:/Users/ana")
                $0.writeText("")
                $0.writeInteger(UInt32(0))
            }
        case 18:
            let source = path()
            return done(rename(source, path()))
        default: return Self.status(id, 8)
        }
    }

    private func attributes(of path: String, following: Bool) -> ByteBuffer? {
        var info = stat()
        guard (following ? stat(path, &info) : lstat(path, &info)) == 0 else { return nil }
        var buffer = ByteBuffer(integer: UInt32(0x1 | 0x4 | 0x8))
        buffer.writeInteger(UInt64(info.st_size))
        buffer.writeInteger(UInt32(info.st_mode))
        buffer.writeInteger(UInt32(info.st_atimespec.tv_sec))
        buffer.writeInteger(UInt32(info.st_mtimespec.tv_sec))
        return buffer
    }

    private func failure(_ id: UInt32) -> ByteBuffer {
        switch errno {
        case ENOENT: Self.status(id, 2)
        case EACCES, EPERM: Self.status(id, 3)
        default: Self.status(id, 4)
        }
    }
}

extension ByteBuffer {
    mutating func writeText(_ text: String) {
        writeInteger(UInt32(text.utf8.count))
        writeString(text)
    }

    fileprivate mutating func readText() -> String {
        readLengthPrefixedSlice(as: UInt32.self).map { String(buffer: $0) } ?? ""
    }
}
