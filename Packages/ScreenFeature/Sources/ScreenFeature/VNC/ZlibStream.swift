import zlib

/// Unpacks one of the endless zlib streams in the protocol, in bounded steps.
///
/// The computer packs each message on its own but keeps one compression history, so a stream lives as long as
/// the connection.
final class ZlibInflater {
    private static let outputSize = 64 * 1024

    // zlib checks that its stream structure never moves.
    private let stream: UnsafeMutablePointer<z_stream>
    private var input: [UInt8] = []
    private var inputPosition = 0
    private var output = [UInt8](repeating: 0, count: outputSize)
    private var outputPosition = 0
    private var outputEnd = 0

    init() throws(RFBError) {
        stream = .allocate(capacity: 1)
        stream.initialize(to: z_stream())
        guard inflateInit_(stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw .malformed
        }
    }

    deinit {
        inflateEnd(stream)
        stream.deallocate()
    }

    /// Starts a message. Call ``endMessage()`` before the next one.
    func beginMessage(_ packed: [UInt8]) {
        input = packed
        inputPosition = 0
    }

    /// Checks that the message held exactly what was read from it.
    func endMessage() throws(RFBError) {
        guard outputPosition == outputEnd else { throw .malformed }
        // What is left can only be the marker that ends a flush, which unpacks to nothing.
        try inflateMore()
        guard outputEnd == 0, inputPosition == input.count else { throw .malformed }
        input = []
        inputPosition = 0
    }

    func byte() throws(RFBError) -> UInt8 {
        if outputPosition == outputEnd { try fill() }
        defer { outputPosition += 1 }
        return output[outputPosition]
    }

    func bytes(_ count: Int) throws(RFBError) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(count)
        while result.count < count {
            if outputPosition == outputEnd { try fill() }
            let end = min(outputEnd, outputPosition + count - result.count)
            result += output[outputPosition..<end]
            outputPosition = end
        }
        return result
    }

    private func fill() throws(RFBError) {
        try inflateMore()
        guard outputEnd > 0 else { throw .malformed }
    }

    private func inflateMore() throws(RFBError) {
        outputPosition = 0
        outputEnd = 0
        // Even without input there can be output that didn't fit last time.
        let available = input.count - inputPosition
        let status = input.withUnsafeMutableBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                stream.pointee.next_in = input.baseAddress.map { $0 + inputPosition }
                stream.pointee.avail_in = UInt32(available)
                stream.pointee.next_out = output.baseAddress
                stream.pointee.avail_out = UInt32(output.count)
                return inflate(stream, Z_SYNC_FLUSH)
            }
        }
        // Running out of input is not an error, because the stream goes on in the next message.
        guard status == Z_OK || status == Z_BUF_ERROR || status == Z_STREAM_END else { throw .malformed }
        inputPosition += available - Int(stream.pointee.avail_in)
        outputEnd = Self.outputSize - Int(stream.pointee.avail_out)
    }
}

/// Packs a single message as a stream that is flushed but never ended.
enum ZlibDeflater {
    static func flushedStream(_ content: [UInt8]) -> [UInt8]? {
        var stream = z_stream()
        guard
            deflateInit_(
                &stream,
                Z_DEFAULT_COMPRESSION,
                ZLIB_VERSION,
                Int32(MemoryLayout<z_stream>.size)
            ) == Z_OK
        else { return nil }
        defer { deflateEnd(&stream) }

        var content = content
        // The bound is for an ended stream. The flush marker needs a few bytes more.
        var output = [UInt8](repeating: 0, count: Int(deflateBound(&stream, UInt(content.count))) + 16)
        let status = content.withUnsafeMutableBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                stream.next_in = input.baseAddress
                stream.avail_in = UInt32(input.count)
                stream.next_out = output.baseAddress
                stream.avail_out = UInt32(output.count)
                return deflate(&stream, Z_SYNC_FLUSH)
            }
        }
        guard status == Z_OK, stream.avail_in == 0, stream.avail_out > 0 else { return nil }
        return Array(output.dropLast(Int(stream.avail_out)))
    }
}
