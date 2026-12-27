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
        private(set) var sourceTextureState: ArtworkBackdropTextureState
        private(set) var destinationTextureState: ArtworkBackdropTextureState
        private var pendingTextureState: ArtworkBackdropTextureState?
        private var transitionStartTime: TimeInterval = 0
        private var transitionDuration: TimeInterval = 0

        init(initialTextureState: ArtworkBackdropTextureState) {
            self.sourceTextureState = initialTextureState
            self.destinationTextureState = initialTextureState
        }

        mutating func enqueue(
            _ textureState: ArtworkBackdropTextureState,
            animated: Bool,
            animationTime: TimeInterval,
            transitionDuration: TimeInterval
        ) {
            advanceIfNeeded(
                animationTime: animationTime,
                transitionDuration: transitionDuration
            )
            if animated, self.transitionDuration > 0 {
                pendingTextureState = textureState
            } else if animated {
                sourceTextureState = destinationTextureState
                destinationTextureState = textureState
                transitionStartTime = animationTime
                self.transitionDuration = transitionDuration
            } else {
                sourceTextureState = textureState
                destinationTextureState = textureState
                pendingTextureState = nil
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

            sourceTextureState = destinationTextureState
            self.transitionDuration = 0
            if let pendingTextureState {
                self.pendingTextureState = nil
                destinationTextureState = pendingTextureState
                transitionStartTime = animationTime
                self.transitionDuration = transitionDuration
            }
        }

        /// Jumps to the newest artwork.
        mutating func finish() {
            sourceTextureState = pendingTextureState ?? destinationTextureState
            destinationTextureState = sourceTextureState
            pendingTextureState = nil
            transitionDuration = 0
        }

        func progress(at animationTime: TimeInterval) -> Float {
            guard transitionDuration > 0 else { return 1 }
            return Float(min(
                1,
                max(0, (animationTime - transitionStartTime) / transitionDuration)
            ))
        }

        func averageLuminosity(at animationTime: TimeInterval) -> Float {
            let transitionProgress = progress(at: animationTime)
            return sourceTextureState.averageLuminosity
                + (destinationTextureState.averageLuminosity
                    - sourceTextureState.averageLuminosity) * transitionProgress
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
                initialTextureState: pipeline.fallbackTextureState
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

        func enqueueArtworkTexture(
            _ artworkTexture: MTLTexture,
            averageLuminosity: Float,
            animated: Bool
        ) {
            enqueueTextureState(
                ArtworkBackdropTextureState(
                    texture: artworkTexture,
                    averageLuminosity: min(1, max(0, averageLuminosity))
                ),
                animated: animated
            )
        }

        func enqueueFallbackTexture(animated: Bool) {
            enqueueTextureState(
                pipeline.fallbackTextureState,
                animated: animated
            )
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
            sourceTextureState: transitionState.sourceTextureState,
            destinationTextureState: transitionState.destinationTextureState,
            transitionProgress: transitionState.progress(at: animationTime),
            animationTime: animationTime,
            drawableSize: metalView.drawableSize,
            backingScaleFactor: backingScaleFactor,
            isDarkAppearance: isDarkAppearance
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

    fileprivate func enqueueTextureState(
        _ textureState: AppleMusicLyrics.ArtworkBackdropTextureState,
        animated: Bool
    ) {
        let animationTime = animationClock.elapsedTime(at: CACurrentMediaTime())
        transitionState.enqueue(
            textureState,
            animated: animated,
            animationTime: animationTime,
            transitionDuration: pipeline.artworkTransitionDuration
        )
    }
}
