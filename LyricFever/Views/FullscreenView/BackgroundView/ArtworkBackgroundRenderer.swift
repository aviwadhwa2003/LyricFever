//
//  ArtworkBackgroundRenderer.swift
//  Lyric Fever
//

#if os(macOS)
import AppKit
import MetalKit
import MetalPerformanceShaders

/// Draws rotating copies of the album art, warps and blurs them at low resolution,
/// then upscales. Only the last pass runs at the output size.
final class ArtworkBackgroundRenderer {
    /// Mirrors `ArtworkSprite` in the shader.
    private struct Sprite {
        var center: SIMD2<Float>
        var halfSize: SIMD2<Float>
        var angle: Float
        var alpha: Float
        var aspect: Float
        var mixAmount: Float
    }

    private static let longSide = 320
    private static let artworkSide = 96
    private static let crossfadeDuration: Float = 1.2

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let spritePipeline, warpPipeline, finalPipeline: MTLRenderPipelineState
    private let blur: MPSImageGaussianBlur
    private var composed, warped, blurred: MTLTexture?
    private var previousArtwork, currentArtwork: MTLTexture?
    private var crossfade: Float = 1
    private var time: Float = 0

    var isCrossfading: Bool { crossfade < 1 }

    init?(device: MTLDevice, library: MTLLibrary? = nil, outputFormat: MTLPixelFormat) {
        guard let queue = device.makeCommandQueue(),
              let library = library ?? device.makeDefaultLibrary() else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, blending: Bool = false) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            if blending {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .sourceAlpha
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let sprite = pipeline("artworkSpriteVertex", "artworkSpriteFragment", .bgra8Unorm, blending: true),
              let warp = pipeline("artworkQuadVertex", "artworkWarpFragment", .bgra8Unorm),
              let final = pipeline("artworkQuadVertex", "artworkFinalFragment", outputFormat) else { return nil }
        self.device = device
        self.queue = queue
        spritePipeline = sprite
        warpPipeline = warp
        finalPipeline = final
        blur = MPSImageGaussianBlur(device: device, sigma: 18)
        blur.edgeMode = .clamp
    }

    func setArtwork(_ image: NSImage?) {
        let texture = makeArtworkTexture(image)
        previousArtwork = currentArtwork ?? texture
        currentArtwork = texture
        crossfade = 0
    }

    /// The art is blurred away anyway, so keep only a tiny copy of it.
    private func makeArtworkTexture(_ image: NSImage?) -> MTLTexture? {
        let side = Self.artworkSide
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        context.setFillColor(CGColor(red: 0.13, green: 0.15, blue: 0.32, alpha: 1))
        context.fill(bounds)
        if let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            context.interpolationQuality = .high
            context.draw(cgImage, in: bounds)
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        guard let data = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: data, bytesPerRow: side * 4)
        return texture
    }

    private func resizeTargets(aspect: Float) {
        let long = Self.longSide
        let width = aspect >= 1 ? long : max(1, Int(Float(long) * aspect))
        let height = aspect >= 1 ? max(1, Int(Float(long) / aspect)) : long
        if composed?.width == width, composed?.height == height { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        composed = device.makeTexture(descriptor: descriptor)
        warped = device.makeTexture(descriptor: descriptor)
        blurred = device.makeTexture(descriptor: descriptor)
    }

    private func pass(_ buffer: MTLCommandBuffer, into target: MTLTexture, draw: (MTLRenderCommandEncoder) -> Void) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        draw(encoder)
        encoder.endEncoding()
    }

    /// `delta` is how far to advance the animation, in seconds. Pass 0 to redraw a still frame.
    @discardableResult
    func render(into output: MTLTexture, delta: Float, present drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        if currentArtwork == nil { setArtwork(nil) }
        time += delta
        crossfade = min(1, crossfade + delta / Self.crossfadeDuration)
        let aspect = Float(output.width) / Float(max(1, output.height))
        resizeTargets(aspect: aspect)
        guard let composed, let warped, let blurred, let currentArtwork,
              let buffer = queue.makeCommandBuffer() else { return nil }

        // (center, size, radians per second, alpha, orbit radius)
        let layout: [(SIMD2<Float>, Float, Float, Float, Float)] = [
            ([ 0.0,  0.0], 1.60,  0.045, 1.0, 0.00),
            ([-0.5,  0.4], 1.00, -0.080, 1.0, 0.18),
            ([ 0.6, -0.3], 0.85,  0.110, 1.0, 0.25),
            ([ 0.2,  0.1], 0.55, -0.150, 0.9, 0.55),
        ]
        pass(buffer, into: composed) { encoder in
            encoder.setRenderPipelineState(spritePipeline)
            encoder.setFragmentTexture(previousArtwork ?? currentArtwork, index: 0)
            encoder.setFragmentTexture(currentArtwork, index: 1)
            // The first copy is drawn twice: once oversized as an opaque base so no corner is left black.
            for (index, item) in ([layout[0]] + layout).enumerated() {
                let (center, size, speed, alpha, orbit) = item
                let phase = time * speed * 1.4 + Float(index) * 1.7
                var sprite = Sprite(center: center + SIMD2(cos(phase), sin(phase)) * orbit,
                                    halfSize: SIMD2(repeating: index == 0 ? 2.6 : size),
                                    angle: time * speed + Float(index) * 2.1,
                                    alpha: alpha,
                                    aspect: aspect,
                                    mixAmount: crossfade)
                encoder.setVertexBytes(&sprite, length: MemoryLayout<Sprite>.stride, index: 0)
                encoder.setFragmentBytes(&sprite, length: MemoryLayout<Sprite>.stride, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        pass(buffer, into: warped) { encoder in
            var time = time
            encoder.setRenderPipelineState(warpPipeline)
            encoder.setFragmentBytes(&time, length: MemoryLayout<Float>.stride, index: 0)
            encoder.setFragmentTexture(composed, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        blur.encode(commandBuffer: buffer, sourceTexture: warped, destinationTexture: blurred)
        pass(buffer, into: output) { encoder in
            encoder.setRenderPipelineState(finalPipeline)
            encoder.setFragmentTexture(blurred, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if let drawable { buffer.present(drawable) }
        buffer.commit()
        return buffer
    }
}
#endif
