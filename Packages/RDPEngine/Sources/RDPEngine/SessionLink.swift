#if FREERDP
    import CFreeRDPBridge
    import Foundation
    import PluggedInCore

    /// Receives the C callbacks of one session. It is created, used and released on the session's thread.
    final class SessionLink {
        struct Pending {
            var input: [ScreenInput]
            var shouldStop: Bool
        }

        private let thread = Thread.current
        private let continuation: AsyncStream<ScreenEvent>.Continuation
        private let takePending: (_ acceptsInput: Bool) -> Pending
        private var session: OpaquePointer?
        private var composer: FrameComposer?
        private var translator = InputTranslator()

        init(
            continuation: AsyncStream<ScreenEvent>.Continuation,
            takePending: @escaping (_ acceptsInput: Bool) -> Pending
        ) {
            self.continuation = continuation
            self.takePending = takePending
        }

        /// The link must outlive the session, which refers to it without retaining it.
        ///
        /// - Throws: `ScreenError.authenticationFailed` if the credential can't be used for RDP.
        func makeSession(
            socket: Int32,
            size: ScreenSize,
            credential: ScreenCredential
        ) throws(ScreenError) -> OpaquePointer {
            guard let username = credential.username, !username.isEmpty,
                let password = credential.password.revealText(), !password.isEmpty,
                ![username, password, credential.domain ?? ""].contains(where: { $0.contains("\0") })
            else { throw .authenticationFailed }

            let (user, domain) = Self.split(username, domain: credential.domain)
            let created = user.withCString { user in
                password.withCString { password in
                    withOptionalCString(domain) { domain in
                        var options = RDPOptions(
                            socket: socket,
                            width: UInt32(clamping: size.width),
                            height: UInt32(clamping: size.height),
                            username: user,
                            domain: domain,
                            password: password
                        )
                        return RDPSessionCreate(&options, callbacks())
                    }
                }
            }
            guard let created else { throw .connectionLost }
            session = created
            return created
        }

        /// Accepts `DOMAIN\user` in the name, the way Windows shows it.
        private static func split(_ username: String, domain: String?) -> (user: String, domain: String?) {
            if let domain, !domain.isEmpty { return (username, domain) }
            let parts = username.split(separator: "\\", maxSplits: 1)
            return parts.count == 2 ? (String(parts[1]), String(parts[0])) : (username, nil)
        }

        // MARK: - Events

        private func resize(_ picture: RDPPicture) -> Bool {
            let source = FrameComposer.Source(
                pixels: UnsafeRawPointer(picture.pixels),
                bytesPerRow: picture.bytesPerRow
            )
            let size = ScreenSize(width: Int(picture.width), height: Int(picture.height))
            composer = FrameComposer(source: source, size: size, inheriting: composer)
            guard let frame = composer?.frame else { return false }
            continuation.yield(.resized(frame))
            return true
        }

        private func redraw(_ change: (inout FrameComposer) -> [ScreenRect]) {
            guard var composer else { return }
            let changed = change(&composer)
            self.composer = composer
            if !changed.isEmpty { continuation.yield(.updated(composer.frame, changed: changed)) }
        }

        private func handlePendingInput() {
            guard let session else { return }
            let pending = takePending(RDPSessionAcceptsInput(session))
            for input in pending.input {
                translator.messages(for: input).forEach(send)
            }
            if let position = translator.position, !pending.input.isEmpty {
                redraw { $0.movePointer(to: position) }
            }
            if pending.shouldStop {
                translator.releaseAll().forEach(send)
                RDPSessionCancel(session)
            }
        }

        private func send(_ message: RDPInput) {
            guard let session else { return }
            switch message {
            case .pointer(let flags, let x, let y): RDPSessionSendPointer(session, flags, x, y)
            case .scancode(let code, let isDown): RDPSessionSendScancode(session, isDown, code)
            case .unicode(let unit, let isDown): RDPSessionSendUnicode(session, isDown, unit)
            case .clipboard(let text):
                let bytes = ClipboardText.encode(text)
                RDPSessionSetClipboard(session, bytes, bytes.count)
            }
        }

        private func callbacks() -> RDPCallbacks {
            RDPCallbacks(
                context: Unmanaged.passUnretained(self).toOpaque(),
                resized: { SessionLink.from($0).resize($1) },
                painted: { context, rects, count in
                    let rects = UnsafeBufferPointer(start: rects, count: count).map(ScreenRect.init)
                    SessionLink.from(context).redraw { $0.update(rects) }
                },
                pointerChanged: { context, shape in
                    let image = shape.map { PointerImage($0.pointee) } ?? .arrow
                    SessionLink.from(context).redraw { $0.setPointer(image) }
                },
                pointerHidden: { SessionLink.from($0).redraw { $0.setPointer(nil) } },
                pointerMoved: { context, x, y in
                    let position = ScreenPoint(x: Int(x), y: Int(y))
                    SessionLink.from(context).redraw { $0.movePointer(to: position) }
                },
                clipboardChanged: { context, bytes, length in
                    let text = ClipboardText.decode(UnsafeBufferPointer(start: bytes, count: length))
                    SessionLink.from(context).continuation.yield(.clipboard(text))
                },
                woken: { SessionLink.from($0).handlePendingInput() }
            )
        }

        private static func from(_ context: UnsafeMutableRawPointer) -> SessionLink {
            let link = Unmanaged<SessionLink>.fromOpaque(context).takeUnretainedValue()
            assert(Thread.current === link.thread)
            return link
        }
    }

    private func withOptionalCString<Result>(
        _ text: String?,
        _ body: (UnsafePointer<CChar>?) -> Result
    ) -> Result {
        guard let text else { return body(nil) }
        return text.withCString(body)
    }

    extension ScreenRect {
        fileprivate init(_ rect: RDPRect) {
            self.init(
                origin: ScreenPoint(x: Int(rect.x), y: Int(rect.y)),
                size: ScreenSize(width: Int(rect.width), height: Int(rect.height))
            )
        }
    }

    extension PointerImage {
        fileprivate init(_ shape: RDPPointerShape) {
            let width = Int(shape.width)
            let height = Int(shape.height)
            self.init(
                straightAlphaPixels: Array(
                    UnsafeBufferPointer(start: shape.pixels, count: width * height * 4)
                ),
                width: width,
                height: height,
                hotspot: CGPoint(x: Int(shape.hotspotX), y: Int(shape.hotspotY))
            )
        }
    }
#endif
