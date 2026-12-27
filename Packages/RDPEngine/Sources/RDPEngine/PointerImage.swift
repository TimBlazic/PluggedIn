import Accelerate
import CoreGraphics

/// The pointer's picture in premultiplied BGRA.
struct PointerImage {
    let size: CGSize
    let hotspot: CGPoint
    let bytesPerRow: Int
    let pixels: [UInt8]

    init(width: Int, height: Int, hotspot: CGPoint, pixels: [UInt8]) {
        size = CGSize(width: width, height: height)
        self.hotspot = hotspot
        bytesPerRow = width * 4
        self.pixels = pixels
    }

    init(straightAlphaPixels: [UInt8], width: Int, height: Int, hotspot: CGPoint) {
        var pixels = straightAlphaPixels
        pixels.withUnsafeMutableBytes { bytes in
            var buffer = vImage_Buffer(
                data: bytes.baseAddress,
                height: vImagePixelCount(height),
                width: vImagePixelCount(width),
                rowBytes: width * 4
            )
            var result = buffer
            // Blue and red are treated alike, so this works for BGRA too.
            vImagePremultiplyData_RGBA8888(&buffer, &result, vImage_Flags(kvImageDoNotTile))
        }
        self.init(width: width, height: height, hotspot: hotspot, pixels: pixels)
    }

    /// Computers ask for their normal arrow by name and don't send a picture of it.
    static let arrow: PointerImage = {
        let width = 13
        let height = 20
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue
                )
            else { return }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.addLines(between: [
                CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 16.5), CGPoint(x: 4.5, y: 12.8),
                CGPoint(x: 7, y: 18.5), CGPoint(x: 9.5, y: 17.4), CGPoint(x: 7, y: 11.8),
                CGPoint(x: 12, y: 11.8),
            ])
            context.closePath()
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.drawPath(using: .fillStroke)
        }
        return PointerImage(width: width, height: height, hotspot: .zero, pixels: pixels)
    }()
}
