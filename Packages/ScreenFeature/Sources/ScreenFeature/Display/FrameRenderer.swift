import CoreGraphics
import IOSurface
import Metal
import MetalPerformanceShaders
import PluggedInCore

/// Scales the computer's picture onto a texture of the view's size.
///
/// Metal reads the surface directly. Apple's scaling filter keeps small text readable when a large screen is
/// shrunk to a phone, which Core Animation's own scaling doesn't.
final class FrameRenderer {
    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let shrinking: MPSImageLanczosScale
    private let enlarging: MPSImageBilinearScale
    private var source: (surface: IOSurface, texture: any MTLTexture)?

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        self.queue = queue
        shrinking = MPSImageLanczosScale(device: device)
        enlarging = MPSImageBilinearScale(device: device)
    }

    /// Prepares the drawing of a frame. The caller commits the returned commands.
    ///
    /// - Parameter picture: Where the picture goes, in the target's pixels.
    func draw(
        _ frame: ScreenFrame,
        to target: any MTLTexture,
        picture: CGRect
    ) -> (any MTLCommandBuffer)? {
        guard let commands = queue.makeCommandBuffer(), let texture = texture(for: frame) else { return nil }

        let scale = Double(picture.width) / Double(texture.width)
        let filter: MPSImageScale = scale < 1 ? shrinking : enlarging
        // The filter covers the whole target and leaves everything beside the picture empty. With a clip
        // rectangle, it would measure the translation from that rectangle's corner.
        filter.edgeMode = .zero
        var transform = MPSScaleTransform(
            scaleX: scale,
            scaleY: scale,
            translateX: picture.minX,
            translateY: picture.minY
        )
        withUnsafePointer(to: &transform) { transform in
            filter.scaleTransform = transform
            filter.encode(commandBuffer: commands, sourceTexture: texture, destinationTexture: target)
            filter.scaleTransform = nil
        }
        return commands
    }

    private func texture(for frame: ScreenFrame) -> (any MTLTexture)? {
        if let source, source.surface === frame.surface { return source.texture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: frame.size.width,
            height: frame.size.height,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: frame.surface, plane: 0)
        else { return nil }
        source = (frame.surface, texture)
        return texture
    }
}
