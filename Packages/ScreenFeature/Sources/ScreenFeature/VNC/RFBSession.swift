import Foundation
import PluggedInCore

/// Speaks the RFB protocol (RFC 6143) with one computer: the login, then its stream of messages.
actor RFBSession {
    struct Server: Sendable {
        var isMac: Bool
    }

    private enum SecurityType {
        static let none: UInt8 = 1
        static let password: UInt8 = 2
        static let macAccount: UInt8 = 30
    }

    static let maximumClipboardLength = 1024 * 1024
    private static let maximumSkippedLength = 256 * 1024 * 1024
    private static let maximumReportedRects = 64

    private let connection: RFBConnection
    private let reader: RFBReader
    private let reminderInterval: Duration
    private var server = Server(isMac: false)
    private var framebuffer: VNCFramebuffer?
    private var zrle: ZRLEDecoder?
    /// `nil` for anything but a Mac, and after a picture it couldn't read.
    private var appleTiles: AppleTileDecoder?
    /// The surface is new and the owner hasn't seen it.
    private var isFrameNew = true
    private var isReadingUpdate = false
    private var needsWholePicture = false
    /// What the list of types said, which arrives before the content.
    private var isMacClipboardPrivate = false
    private var updates = 0

    /// - Parameter reminderInterval: How long to wait for a change before asking for it again.
    init(connection: RFBConnection, reminderInterval: Duration = .seconds(1)) {
        self.connection = connection
        self.reminderInterval = reminderInterval
        reader = RFBReader(connection: connection)
    }

    // MARK: - Login

    func logIn(_ credential: ScreenCredential) async throws -> Server {
        let minorVersion = try await agreeOnVersion()
        try await authenticate(credential, minorVersion: minorVersion)

        let sharesScreen: UInt8 = 1
        try await connection.send([sharesScreen])
        let size = ScreenSize(width: try await reader.uint16(), height: try await reader.uint16())
        try await reader.skip(16)
        let nameLength = try await reader.uint32()
        guard nameLength <= 64 * 1024 else { throw RFBError.malformed }
        try await reader.skip(Int(nameLength))

        framebuffer = try VNCFramebuffer(size: size)
        zrle = try ZRLEDecoder()
        if server.isMac {
            appleTiles = AppleTileDecoder()
            try await connection.send(MacPasteboard.startWatching)
        }
        try await connection.send(
            RFBMessage.setPixelFormat + RFBMessage.setEncodings(withAppleTiles: server.isMac)
                + RFBMessage.updateRequest(for: size, incremental: false)
        )
        return server
    }

    private func agreeOnVersion() async throws -> Int {
        let banner = String(decoding: try await reader.bytes(12), as: UTF8.self)
        guard let match = banner.wholeMatch(of: /RFB (\d{3})\.(\d{3})\n/),
            let major = Int(match.1), let minor = Int(match.2), major >= 3
        else { throw RFBError.unsupported }

        // Only Apple uses this number, for what is otherwise 3.8.
        server.isMac = major == 3 && minor == 889
        let agreed = major > 3 || minor >= 8 ? 8 : minor == 7 ? 7 : 3
        try await connection.send(Array("RFB 003.00\(agreed)\n".utf8))
        return agreed
    }

    private func authenticate(_ credential: ScreenCredential, minorVersion: Int) async throws {
        let type: UInt8
        if minorVersion == 3 {
            // The oldest version lets the computer decide.
            let decided = try await reader.uint32()
            guard decided != 0 else { throw RFBError.disconnected }
            type = try chooseSecurity(from: [UInt8(exactly: decided) ?? 0], for: credential)
        } else {
            let count = try await reader.uint8()
            guard count > 0 else { throw RFBError.disconnected }
            type = try chooseSecurity(from: try await reader.bytes(Int(count)), for: credential)
            try await connection.send([type])
        }

        switch type {
        case SecurityType.macAccount:
            guard let username = credential.username else { throw RFBError.loginRejected }
            let challenge = try await readMacChallenge()
            try await connection.send(
                VNCLogin.macResponse(to: challenge, username: username, password: credential.password)
            )
        case SecurityType.password:
            let challenge = try await reader.bytes(16)
            try await connection.send(
                VNCLogin.passwordResponse(challenge: challenge, password: credential.password)
            )
        default:
            if minorVersion < 8 { return }
        }
        guard try await reader.uint32() == 0 else { throw RFBError.loginRejected }
    }

    /// An account password is only ever used for an account login. The classic one would send something its
    /// first eight characters can be guessed from.
    private func chooseSecurity(from offered: [UInt8], for credential: ScreenCredential) throws -> UInt8 {
        let hasUsername = credential.username?.isEmpty == false
        if hasUsername, offered.contains(SecurityType.macAccount) { return SecurityType.macAccount }
        if !hasUsername, !credential.password.isEmpty, offered.contains(SecurityType.password) {
            return SecurityType.password
        }
        if offered.contains(SecurityType.none) { return SecurityType.none }
        let couldLogIn = offered.contains(SecurityType.macAccount) || offered.contains(SecurityType.password)
        throw couldLogIn ? RFBError.loginRejected : RFBError.unsupported
    }

    private func readMacChallenge() async throws -> VNCLogin.MacChallenge {
        let generator = try await reader.bytes(2)
        let length = try await reader.uint16()
        guard VNCLogin.MacChallenge.keyLengths.contains(length) else { throw RFBError.unsupported }
        return VNCLogin.MacChallenge(
            generator: generator,
            prime: try await reader.bytes(length),
            publicKey: try await reader.bytes(length)
        )
    }

    // MARK: - Messages from the computer

    /// Reads messages until the connection ends, which it reports by throwing.
    func run(_ report: @Sendable (ScreenEvent) -> Void) async throws {
        let reminders = Task { try await remind() }
        defer { reminders.cancel() }
        while true {
            switch try await reader.uint8() {
            case 0: try await readUpdate(report)
            case 1: try await skipColorMap()
            case 2: break  // The bell.
            case 3: try await readClipboard(report)
            case MacPasteboard.statusMessage where server.isMac: try await readMacStatus()
            case MacPasteboard.contentMessage where server.isMac: try await readMacClipboard(report)
            default: throw RFBError.malformed
            }
        }
    }

    /// Asks again while nothing changes. A Mac can lose a request, and without one the picture would stand still
    /// for good. Asking twice does no harm.
    private func remind() async throws {
        while true {
            let known = updates
            try await Task.sleep(for: reminderInterval)
            guard updates == known, !isReadingUpdate, let size = framebuffer?.size else { continue }
            try await connection.send(RFBMessage.updateRequest(for: size, incremental: true))
        }
    }

    private func readUpdate(_ report: @Sendable (ScreenEvent) -> Void) async throws {
        guard let currentSize = framebuffer?.size else { throw RFBError.malformed }
        isReadingUpdate = true
        defer { isReadingUpdate = false }
        updates += 1
        try await reader.skip(1)
        let count = try await reader.uint16()

        var changed: [ScreenRect] = []
        for _ in 0..<count {
            let rect = ScreenRect(
                origin: ScreenPoint(x: try await reader.uint16(), y: try await reader.uint16()),
                size: ScreenSize(width: try await reader.uint16(), height: try await reader.uint16())
            )
            let number = Int32(bitPattern: try await reader.uint32())
            guard let encoding = RFBMessage.Encoding(rawValue: number) else { throw RFBError.malformed }
            if encoding == .lastRect { break }
            switch encoding {
            case .desktopSize:
                try resize(to: rect.size)
                changed = []
            case .extendedDesktopSize:
                let screens = Int(try await reader.uint8())
                try await reader.skip(3 + screens * 16)
                // The upper left corner holds a status here. Anything but 0 leaves the size as it was.
                if rect.origin.y == 0 { try resize(to: rect.size) }
            case .raw, .copyRect, .zrle, .appleTiles, .lastRect:
                guard try await draw(rect, encoding) else { continue }
                changed.append(rect)
                if changed.count > Self.maximumReportedRects { changed = [changed.bounds] }
            }
        }

        guard let framebuffer else { return }
        if framebuffer.size != currentSize { needsWholePicture = true }
        // Not any sooner: a Mac forgets a request that comes while it is still sending an update.
        try await connection.send(
            RFBMessage.updateRequest(for: framebuffer.size, incremental: !needsWholePicture)
        )
        needsWholePicture = false
        guard !changed.isEmpty else { return }
        report(isFrameNew ? .resized(framebuffer.frame) : .updated(framebuffer.frame, changed: changed))
        isFrameNew = false
    }

    private func resize(to size: ScreenSize) throws {
        guard size != framebuffer?.size else { return }
        framebuffer = try VNCFramebuffer(size: size)
        isFrameNew = true
    }

    /// - Returns: Whether the picture changed.
    private func draw(_ rect: ScreenRect, _ encoding: RFBMessage.Encoding) async throws -> Bool {
        guard let framebuffer, framebuffer.contains(rect) else { throw RFBError.malformed }
        switch encoding {
        case .copyRect:
            let source = ScreenPoint(x: try await reader.uint16(), y: try await reader.uint16())
            try framebuffer.draw { (canvas) throws(RFBError) in try canvas.copy(from: source, to: rect) }
        case .zrle:
            let length = Int(try await reader.uint32())
            guard length <= ZRLEDecoder.maximumLength(for: rect.size) else { throw RFBError.malformed }
            let packed = try await reader.bytes(length)
            try zrle?.decode(packed, into: rect, of: framebuffer)
        case .appleTiles where server.isMac:
            return try await drawAppleTiles(rect, in: framebuffer)
        case .raw:
            try await drawRaw(rect, in: framebuffer)
        default:
            throw RFBError.malformed
        }
        return true
    }

    /// If a picture can't be read, the Mac is asked for one in the public encoding instead.
    private func drawAppleTiles(_ rect: ScreenRect, in framebuffer: VNCFramebuffer) async throws -> Bool {
        let length = Int(try await reader.uint32())
        guard length <= AppleTileDecoder.maximumLength(for: rect.size) else { throw RFBError.malformed }
        let body = try await reader.bytes(length)
        do {
            return try appleTiles?.decode(body, into: rect, of: framebuffer) ?? false
        } catch {
            appleTiles = nil
            needsWholePicture = true
            try await connection.send(RFBMessage.setEncodings(withAppleTiles: false))
            return true
        }
    }

    private func drawRaw(_ rect: ScreenRect, in framebuffer: VNCFramebuffer) async throws {
        guard rect.size.width > 0 else { return }
        let rowsAtOnce = max(1, 64 * 1024 / rect.size.width)
        for y in stride(from: 0, to: rect.size.height, by: rowsAtOnce) {
            let part = ScreenRect(
                origin: ScreenPoint(x: rect.origin.x, y: rect.origin.y + y),
                size: ScreenSize(width: rect.size.width, height: min(rowsAtOnce, rect.size.height - y))
            )
            let bytes = try await reader.bytes(part.size.width * part.size.height * 4)
            let pixels = bytes.withUnsafeBytes { bytes in
                (0..<(bytes.count / 4)).map { index in
                    0xFF00_0000
                        | UInt32(
                            littleEndian: bytes.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
                        )
                }
            }
            try framebuffer.draw { (canvas) throws(RFBError) in
                let result = pixels.withUnsafeBufferPointer { pixels in
                    Result { () throws(RFBError) in try canvas.write(pixels, to: part) }
                }
                try result.get()
            }
        }
    }

    /// We always ask for true color, so there is no color map to change.
    private func skipColorMap() async throws {
        try await reader.skip(3)
        let colors = try await reader.uint16()
        try await reader.skip(colors * 6)
    }

    private func readClipboard(_ report: @Sendable (ScreenEvent) -> Void) async throws {
        try await reader.skip(3)
        let length = Int(try await reader.uint32())
        guard let bytes = try await readBounded(length) else { return }
        guard let text = String(bytes: bytes, encoding: .isoLatin1) else { return }
        report(.clipboard(text))
    }

    private func readMacStatus() async throws {
        try await reader.skip(1)
        let body = try await reader.bytes(reader.uint16())
        guard body.count >= 4, Int(body[2]) << 8 | Int(body[3]) == MacPasteboard.changedStatus else { return }
        try await connection.send(MacPasteboard.fetch(typesOnly: true))
    }

    private func readMacClipboard(_ report: @Sendable (ScreenEvent) -> Void) async throws {
        let header = try await reader.bytes(7)
        let hasTypesOnly = header[1] & 1 != 0
        let archiveSize = Int(try await reader.uint32())
        let packedLength = Int(try await reader.uint32())
        guard let packed = try await readBounded(packedLength),
            archiveSize <= 4 * Self.maximumClipboardLength,
            let content = try MacPasteboard.content(in: packed, archiveSize: archiveSize)
        else { return }
        if hasTypesOnly {
            isMacClipboardPrivate = content.isPrivate
            // Fetching only now keeps a copied picture from crossing the network for nothing.
            try await connection.send(MacPasteboard.fetch(typesOnly: false))
        } else if content.text.utf8.count <= Self.maximumClipboardLength {
            report(.clipboard(content.text, isPrivate: content.isPrivate || isMacClipboardPrivate))
        }
    }

    /// Skips content that is too long to keep and returns `nil` for it.
    private func readBounded(_ length: Int) async throws -> [UInt8]? {
        guard length <= Self.maximumSkippedLength else { throw RFBError.malformed }
        guard length <= Self.maximumClipboardLength else {
            try await reader.skip(length)
            return nil
        }
        return try await reader.bytes(length)
    }
}

extension [ScreenRect] {
    /// The smallest rectangle around all of them.
    fileprivate var bounds: ScreenRect {
        let left = map(\.origin.x).min() ?? 0
        let top = map(\.origin.y).min() ?? 0
        let right = map { $0.origin.x + $0.size.width }.max() ?? 0
        let bottom = map { $0.origin.y + $0.size.height }.max() ?? 0
        return ScreenRect(
            origin: ScreenPoint(x: left, y: top),
            size: ScreenSize(width: right - left, height: bottom - top)
        )
    }
}
