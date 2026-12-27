//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkBackdropRenderer.swift,
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import Metal
import MetalKit
import MetalPerformanceShaders
import QuartzCore

extension AppleMusicLyrics {
    struct ArtworkBackdropTransitionState {
        private(set) var sourceTexture: MTLTexture
        private(set) var destinationTexture: MTLTexture
        private var pendingTexture: MTLTexture?
        private var transitionStartTime: TimeInterval = 0
        private var transitionDuration: TimeInterval = 0

        init(initialTexture: MTLTexture) {
            self.sourceTexture = initialTexture
            self.destinationTexture = initialTexture
        }

        mutating func enqueue(
            _ texture: MTLTexture,
            animated: Bool,
            animationTime: TimeInterval,
            transitionDuration: TimeInterval
        ) {
            advanceIfNeeded(
                animationTime: animationTime,
                transitionDuration: transitionDuration
            )
            if animated, self.transitionDuration > 0 {
                pendingTexture = texture
            } else if animated {
                sourceTexture = destinationTexture
                destinationTexture = texture
                transitionStartTime = animationTime
                self.transitionDuration = transitionDuration
            } else {
                sourceTexture = texture
                destinationTexture = texture
                pendingTexture = nil
                transitionStartTime = animationTime
                self.transitionDuration = 0
            }
        }

        mutating func advanceIfNeeded(
            animationTime: TimeInterval,
            transitionDuration: TimeInterval
        ) {
            guard self.transitionDuration > 0,
                  progress(at: animationTime) >= 1
            else {
                return
            }

            sourceTexture = destinationTexture
            self.transitionDuration = 0
            if let pendingTexture {
                self.pendingTexture = nil
                destinationTexture = pendingTexture
                transitionStartTime = animationTime
                self.transitionDuration = transitionDuration
            }
        }

        /// Jumps to the newest artwork.
        mutating func finish() {
            sourceTexture = pendingTexture ?? destinationTexture
            destinationTexture = sourceTexture
            pendingTexture = nil
            transitionDuration = 0
        }

        func progress(at animationTime: TimeInterval) -> Float {
            guard transitionDuration > 0 else { return 1 }
            return Float(min(
                1,
                max(0, (animationTime - transitionStartTime) / transitionDuration)
            ))
        }
    }

    enum ArtworkBackdropRendererCreationError: Error {
        case metalPerformanceShadersUnavailable
        case unableToCreateCommandQueue
    }

    /// Drives one `ArtworkBackdropFramePipeline` from `MTKView`'s display
    /// cadence: owns the command queue, the artwork transition queue, the
    /// pausable animation clock, and hands the
    /// pipeline a fully described frame context.
    final class ArtworkBackdropRenderer {
        let drawablePixelFormat: MTLPixelFormat

        private let metalDevice: MTLDevice
        private let commandQueue: MTLCommandQueue
        private let pipeline: any ArtworkBackdropFramePipeline

        private var transitionState: ArtworkBackdropTransitionState
        private var animationClock = ArtworkGradientAnimationClock()
        private var backingScaleFactor: CGFloat = 1
        private var isDarkAppearance = true
        var spectrum: SIMD4<Float> = .zero

        init(
            device metalDevice: MTLDevice,
            pipeline: any ArtworkBackdropFramePipeline
        ) throws {
            guard MPSSupportsMTLDevice(metalDevice) else {
                throw ArtworkBackdropRendererCreationError
                    .metalPerformanceShadersUnavailable
            }
            guard let commandQueue = metalDevice.makeCommandQueue() else {
                throw ArtworkBackdropRendererCreationError.unableToCreateCommandQueue
            }

            self.metalDevice = metalDevice
            self.commandQueue = commandQueue
            self.pipeline = pipeline
            self.drawablePixelFormat = pipeline.drawablePixelFormat
            self.transitionState = ArtworkBackdropTransitionState(
                initialTexture: pipeline.fallbackTexture
            )
        }

        /// The display properties a pipeline's look depends on: Music's blur
        /// radius is specified in points, and its darkening follows the
        /// effective appearance.
        func setDisplayEnvironment(backingScaleFactor: CGFloat, isDarkAppearance: Bool) {
            self.backingScaleFactor = max(1, backingScaleFactor)
            self.isDarkAppearance = isDarkAppearance
        }

        func setAnimating(_ isAnimating: Bool) {
            animationClock.setPaused(!isAnimating, timestamp: CACurrentMediaTime())
        }

        func enqueueArtworkTexture(_ artworkTexture: MTLTexture, animated: Bool) {
            enqueueTexture(artworkTexture, animated: animated)
        }

        func enqueueFallbackTexture(animated: Bool) {
            enqueueTexture(pipeline.fallbackTexture, animated: animated)
        }

        func finishTransition() {
            transitionState.finish()
        }

        func drawableSizeWillChange(_ drawableSize: CGSize) {
            pipeline.drawableSizeWillChange(drawableSize)
        }
    }
}

extension AppleMusicLyrics.ArtworkBackdropRenderer {
    func draw(in metalView: MTKView) {
        autoreleasepool {
            drawFrame(in: metalView)
        }
    }

    private func drawFrame(in metalView: MTKView) {
        let animationTime = animationClock.elapsedTime(at: CACurrentMediaTime())
        transitionState.advanceIfNeeded(
            animationTime: animationTime,
            transitionDuration: pipeline.artworkTransitionDuration
        )
        let context = AppleMusicLyrics.ArtworkBackdropFrameContext(
            sourceTexture: transitionState.sourceTexture,
            destinationTexture: transitionState.destinationTexture,
            transitionProgress: transitionState.progress(at: animationTime),
            animationTime: animationTime,
            drawableSize: metalView.drawableSize,
            backingScaleFactor: backingScaleFactor,
            isDarkAppearance: isDarkAppearance,
            spectrum: spectrum
        )
        guard pipeline.prepareResources(for: context) != .failed,
              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return }
        commandBuffer.label = "Artwork Backdrop Command Buffer"
        // The offscreen passes are encoded before asking for a drawable, so it is held as briefly as possible.
        guard pipeline.encodeOffscreenFrame(commandBuffer: commandBuffer, context: context),
              let renderPassDescriptor = metalView.currentRenderPassDescriptor,
              let drawable = metalView.currentDrawable,
              pipeline.encodeFinalFrame(commandBuffer: commandBuffer,
                                        renderPassDescriptor: renderPassDescriptor,
                                        context: context)
        else { return }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    fileprivate func enqueueTexture(
        _ texture: MTLTexture,
        animated: Bool
    ) {
        let animationTime = animationClock.elapsedTime(at: CACurrentMediaTime())
        transitionState.enqueue(
            texture,
            animated: animated,
            animationTime: animationTime,
            transitionDuration: pipeline.artworkTransitionDuration
        )
    }
}
