import Foundation
import NIOCore

/// Messages of SFTP version 3, the version OpenSSH speaks:
/// https://datatracker.ietf.org/doc/html/draft-ietf-secsh-filexfer-02
enum SFTPRequest: Sendable {
    case resolvePath(String)
    case attributes(String)
    /// The attributes of a link itself instead of the file it points to.
    case linkAttributes(String)
    case openFolder(String)
    case readFolder(ByteBuffer)
    /// Permissions apply only to a file this creates.
    case open(String, SFTPOpenMode, permissions: UInt16? = nil)
    case setPermissions(ByteBuffer, UInt16)
    case read(ByteBuffer, offset: UInt64, length: UInt32)
    case write(ByteBuffer, offset: UInt64, ByteBuffer)
    case close(ByteBuffer)
    case createFolder(String)
    case removeFolder(String)
    case removeFile(String)
    case rename(String, String)

    static func initialization() -> ByteBuffer {
        var buffer = ByteBuffer()
        buffer.writeInteger(UInt32(5))
        buffer.writeInteger(UInt8(1))
        buffer.writeInteger(SFTPResponse.version)
        return buffer
    }

    func encoded(id: UInt32) -> ByteBuffer {
        var body = ByteBuffer()
        body.writeInteger(type)
        body.writeInteger(id)
        switch self {
        case .resolvePath(let path), .attributes(let path), .linkAttributes(let path), .openFolder(let path),
            .removeFolder(let path), .removeFile(let path):
            body.writeSFTPString(path)
        case .readFolder(let handle), .close(let handle):
            body.writeSFTPString(handle)
        case .open(let path, let mode, let permissions):
            body.writeSFTPString(path)
            body.writeInteger(mode.rawValue)
            body.writeSFTPAttributes(permissions: permissions)
        case .setPermissions(let handle, let permissions):
            body.writeSFTPString(handle)
            body.writeSFTPAttributes(permissions: permissions)
        case .read(let handle, let offset, let length):
            body.writeSFTPString(handle)
            body.writeInteger(offset)
            body.writeInteger(length)
        case .write(let handle, let offset, let data):
            body.writeSFTPString(handle)
            body.writeInteger(offset)
            body.writeSFTPString(data)
        case .createFolder(let path):
            body.writeSFTPString(path)
            body.writeInteger(UInt32(0))
        case .rename(let source, let destination):
            body.writeSFTPString(source)
            body.writeSFTPString(destination)
        }

        var packet = ByteBuffer()
        packet.reserveCapacity(4 + body.readableBytes)
        packet.writeInteger(UInt32(body.readableBytes))
        packet.writeBuffer(&body)
        return packet
    }

    private var type: UInt8 {
        switch self {
        case .open: 3
        case .close: 4
        case .read: 5
        case .write: 6
        case .linkAttributes: 7
        case .setPermissions: 10
        case .openFolder: 11
        case .readFolder: 12
        case .removeFile: 13
        case .createFolder: 14
        case .removeFolder: 15
        case .resolvePath: 16
        case .attributes: 17
        case .rename: 18
        }
    }
}

enum SFTPOpenMode: UInt32, Sendable {
    case read = 0x01
    /// Write, create, and fail if the file exists.
    case createNew = 0x2A
}

enum SFTPResponse: Sendable {
    static let version: UInt32 = 3
    /// The most OpenSSH sends in one message.
    static let maximumLength = 256 * 1024
    private static let maximumHandleLength = 256

    case status(SFTPStatus, message: String)
    case handle(ByteBuffer)
    case data(ByteBuffer)
    case names([SFTPName])
    case attributes(SFTPAttributes)

    /// Reads the body of a message that follows its length, type and identifier. Returns `nil` if the message
    /// is malformed or of an unknown type.
    init?(type: UInt8, body: inout ByteBuffer) {
        switch type {
        case 101:
            guard let code = body.readInteger(as: UInt32.self) else { return nil }
            // Some servers leave out the message.
            let message = body.readSFTPString().map { String(buffer: $0) } ?? ""
            self = .status(SFTPStatus(rawValue: code), message: message)
        case 102:
            guard let handle = body.readSFTPString(), handle.readableBytes <= Self.maximumHandleLength else {
                return nil
            }
            self = .handle(handle)
        case 103:
            guard let data = body.readSFTPString() else { return nil }
            self = .data(data)
        case 104:
            guard let count = body.readInteger(as: UInt32.self) else { return nil }
            var names: [SFTPName] = []
            for _ in 0..<count {
                guard let name = body.readSFTPString(), body.readSFTPString() != nil,
                    let attributes = SFTPAttributes(from: &body)
                else { return nil }
                names.append(
                    SFTPName(
                        text: String(validating: name.readableBytesView, as: UTF8.self),
                        attributes: attributes
                    )
                )
            }
            self = .names(names)
        case 105:
            guard let attributes = SFTPAttributes(from: &body) else { return nil }
            self = .attributes(attributes)
        default:
            return nil
        }
    }
}

struct SFTPStatus: RawRepresentable, Equatable, Sendable {
    let rawValue: UInt32

    static let ok = SFTPStatus(rawValue: 0)
    static let endOfFile = SFTPStatus(rawValue: 1)
    static let noSuchFile = SFTPStatus(rawValue: 2)
    static let permissionDenied = SFTPStatus(rawValue: 3)
    /// Any other reason. Servers use it when a file exists or a folder isn't empty.
    static let failure = SFTPStatus(rawValue: 4)
}

struct SFTPName: Sendable {
    /// `nil` if the name isn't valid UTF-8. Changing it to valid text would name a different file.
    let text: String?
    let attributes: SFTPAttributes
}

struct SFTPAttributes: Sendable {
    var size: UInt64?
    var permissions: UInt32?
    var modified: UInt32?

    init?(from buffer: inout ByteBuffer) {
        guard let flags = buffer.readInteger(as: UInt32.self) else { return nil }
        if flags & 0x1 != 0 {
            guard let size = buffer.readInteger(as: UInt64.self) else { return nil }
            self.size = size
        }
        if flags & 0x2 != 0 {
            guard buffer.readInteger(as: UInt64.self) != nil else { return nil }
        }
        if flags & 0x4 != 0 {
            guard let permissions = buffer.readInteger(as: UInt32.self) else { return nil }
            self.permissions = permissions
        }
        if flags & 0x8 != 0 {
            guard let times = buffer.readMultipleIntegers(as: (UInt32, UInt32).self) else { return nil }
            modified = times.1
        }
        if flags & 0x8000_0000 != 0 {
            guard let count = buffer.readInteger(as: UInt32.self) else { return nil }
            for _ in 0..<count {
                guard buffer.readSFTPString() != nil, buffer.readSFTPString() != nil else { return nil }
            }
        }
    }
}

extension ByteBuffer {
    fileprivate mutating func writeSFTPString(_ text: String) {
        writeInteger(UInt32(text.utf8.count))
        writeString(text)
    }

    fileprivate mutating func writeSFTPAttributes(permissions: UInt16?) {
        writeInteger(UInt32(permissions == nil ? 0 : 0x4))
        if let permissions { writeInteger(UInt32(permissions)) }
    }

    fileprivate mutating func writeSFTPString(_ bytes: ByteBuffer) {
        writeInteger(UInt32(bytes.readableBytes))
        writeImmutableBuffer(bytes)
    }

    fileprivate mutating func readSFTPString() -> ByteBuffer? {
        readLengthPrefixedSlice(as: UInt32.self)
    }
}
