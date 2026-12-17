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

    struct ArtworkBackdropFrameTarget {
        let renderPassDescriptor: MTLRenderPassDescriptor
        let drawable: CAMetalDrawable
        let acquisitionDuration: TimeInterval
    }


    /// Drives one `ArtworkBackdropFramePipeline` from `MTKView`'s display
    /// cadence: owns the command queue, the artwork transition queue, the
    /// pausable animation clock and the frame diagnostics, and hands the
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

        func setRenderingState(
            isFrameRenderingAllowed: Bool,
            isContinuousRenderingEnabled: Bool,
            preferredFramesPerSecond: Int
        ) {
            animationClock.setPaused(
                !isContinuousRenderingEnabled,
                timestamp: CACurrentMediaTime()
            )
        }

        func setPreferredFramesPerSecond(
            previousFramesPerSecond: Int,
            currentFramesPerSecond: Int
        ) {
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
        let frameTimestamp = CACurrentMediaTime()
        let expectedFrameDuration = 1
            / TimeInterval(max(1, metalView.preferredFramesPerSecond))
        let animationTime = animationClock.elapsedTime(at: frameTimestamp)
        transitionState.advanceIfNeeded(
            animationTime: animationTime,
            transitionDuration: pipeline.artworkTransitionDuration
        )
        let frameContext = AppleMusicLyrics.ArtworkBackdropFrameContext(
            sourceTextureState: transitionState.sourceTextureState,
            destinationTextureState: transitionState.destinationTextureState,
            transitionProgress: transitionState.progress(at: animationTime),
            animationTime: animationTime,
            drawableSize: metalView.drawableSize,
            backingScaleFactor: backingScaleFactor,
            isDarkAppearance: isDarkAppearance
        )
        guard prepareResources(for: frameContext) else {
            return
        }

        let commandBufferCreationStartTimestamp = CACurrentMediaTime()
        let commandBuffer = makeCommandBuffer()
        let commandBufferCreationDuration = CACurrentMediaTime()
            - commandBufferCreationStartTimestamp
        guard let commandBuffer else { return }
        configureErrorReporting(for: commandBuffer)

        let offscreenEncodingStartTimestamp = CACurrentMediaTime()
        guard encodeOffscreenFrame(
            commandBuffer: commandBuffer,
            context: frameContext
        ) else {
            return
        }
        let offscreenEncodingDuration = CACurrentMediaTime()
            - offscreenEncodingStartTimestamp

        guard let frameTarget = acquireFrameTarget(from: metalView) else {
            return
        }

        let finalEncodingStartTimestamp = CACurrentMediaTime()
        guard encodeFinalFrame(
            commandBuffer: commandBuffer,
            renderPassDescriptor: frameTarget.renderPassDescriptor,
            context: frameContext
        ) else {
            return
        }
        let finalEncodingDuration = CACurrentMediaTime()
            - finalEncodingStartTimestamp
        let commandEncodingDuration = offscreenEncodingDuration
            + finalEncodingDuration

        let commandSubmissionStartTimestamp = CACurrentMediaTime()
        submit(
            commandBuffer: commandBuffer,
            drawable: frameTarget.drawable
        )
        let frameCompletionTimestamp = CACurrentMediaTime()
        let commandSubmissionDuration = frameCompletionTimestamp
            - commandSubmissionStartTimestamp
    }

    private func makeCommandBuffer() -> MTLCommandBuffer? {
        return commandQueue.makeCommandBuffer()
    }

    private func submit(
        commandBuffer: MTLCommandBuffer,
        drawable: CAMetalDrawable
    ) {
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

extension AppleMusicLyrics.ArtworkBackdropRenderer {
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

    fileprivate func acquireFrameTarget(from metalView: MTKView) -> AppleMusicLyrics.ArtworkBackdropFrameTarget? {
        let acquisitionStartTimestamp = CACurrentMediaTime()
        let renderPassDescriptor = metalView.currentRenderPassDescriptor
        let acquisitionDuration = CACurrentMediaTime() - acquisitionStartTimestamp
        guard let renderPassDescriptor,
              let drawable = metalView.currentDrawable
        else {
            return nil
        }
        return AppleMusicLyrics.ArtworkBackdropFrameTarget(
            renderPassDescriptor: renderPassDescriptor,
            drawable: drawable,
            acquisitionDuration: acquisitionDuration
        )
    }

    fileprivate func encodeOffscreenFrame(
        commandBuffer: MTLCommandBuffer,
        context: AppleMusicLyrics.ArtworkBackdropFrameContext
    ) -> Bool {
        return pipeline.encodeOffscreenFrame(commandBuffer: commandBuffer, context: context)
    }

    fileprivate func encodeFinalFrame(
        commandBuffer: MTLCommandBuffer,
        renderPassDescriptor: MTLRenderPassDescriptor,
        context: AppleMusicLyrics.ArtworkBackdropFrameContext
    ) -> Bool {
        return pipeline.encodeFinalFrame(
            commandBuffer: commandBuffer,
            renderPassDescriptor: renderPassDescriptor,
            context: context
        )
    }

    fileprivate func prepareResources(
        for context: AppleMusicLyrics.ArtworkBackdropFrameContext
    ) -> Bool {
        switch pipeline.prepareResources(for: context) {
        case .ready:
            return true
        case .failed:
            return false
        case .rebuilt:
            let drawableWidth = context.drawableSize.width
            let drawableHeight = context.drawableSize.height
            let drawablePixelFormatRawValue = pipeline.drawablePixelFormat.rawValue
            return true
        }
    }

    fileprivate func configureErrorReporting(for commandBuffer: MTLCommandBuffer) {
        commandBuffer.label = "Artwork Backdrop Command Buffer"
        commandBuffer.addCompletedHandler { completedCommandBuffer in
            guard completedCommandBuffer.status == .error else { return }
            let errorDescription = completedCommandBuffer.error?.localizedDescription
                ?? "unknown"
        }
    }
}
