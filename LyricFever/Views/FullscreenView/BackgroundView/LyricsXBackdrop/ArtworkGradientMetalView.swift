//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkGradientMetalView.swift,
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import AppKit
import MetalKit

extension AppleMusicLyrics {
    final class ArtworkGradientMetalView: MTKView, MTKViewDelegate {
        private let drawableScale: CGFloat
        private let renderer: ArtworkBackdropRenderer

        init(
            frame frameRect: NSRect,
            device metalDevice: MTLDevice,
            pipeline: any ArtworkBackdropFramePipeline,
            drawableScale: CGFloat = 1
        ) throws {
            self.drawableScale = drawableScale
            self.renderer = try ArtworkBackdropRenderer(
                device: metalDevice,
                pipeline: pipeline
            )

            super.init(frame: frameRect, device: metalDevice)

            delegate = self
            framebufferOnly = true
            colorPixelFormat = renderer.drawablePixelFormat
            depthStencilPixelFormat = .invalid
            sampleCount = 1
            preferredFramesPerSecond = ArtworkGradientRenderingPolicy.backdropFramesPerSecond
            enableSetNeedsDisplay = false
            autoResizeDrawable = false
            presentsWithTransaction = false
            clearColor = pipeline.clearColor
            colorspace = pipeline.drawableColorSpace
            isPaused = true
            refreshDisplayEnvironment()
            updateDrawableSize()
        }

        @available(*, unavailable)
        required init(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isOpaque: Bool {
            true
        }

        override func layout() {
            super.layout()
            refreshDisplayEnvironment()
            updateDrawableSize()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            refreshDisplayEnvironment()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            refreshDisplayEnvironment()
            updateDrawableSize()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            refreshDisplayEnvironment()
            requestSingleFrame()
        }

        /// Runs or freezes the display link and the animation clock together. Freezing finishes any
        /// cross-fade, which the frozen clock never would.
        func setAnimating(_ isAnimating: Bool) {
            guard isPaused == isAnimating else { return }
            isPaused = !isAnimating
            renderer.setAnimating(isAnimating)
            if !isAnimating {
                renderer.finishTransition()
                requestSingleFrame()
            }
        }

        /// Picked up by the next frame; a paused view is not redrawn for it.
        func setSpectrum(_ spectrum: SIMD4<Float>) {
            renderer.spectrum = spectrum
        }

        func setArtworkTexture(_ artworkTexture: MTLTexture, animated: Bool) {
            renderer.enqueueArtworkTexture(artworkTexture, animated: animated)
            requestSingleFrame()
        }

        func setFallbackArtwork(animated: Bool) {
            renderer.enqueueFallbackTexture(animated: animated)
            requestSingleFrame()
        }

        func requestSingleFrame() {
            guard isPaused, !bounds.isEmpty else { return }
            draw()
        }

        func draw(in view: MTKView) {
            renderer.draw(in: view)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            renderer.drawableSizeWillChange(size)
        }

        private func refreshDisplayEnvironment() {
            // `convertToBacking` on a view that has no size yet (it is created before SwiftUI lays it
            // out) answers with infinity, which made the blur radius infinite and the whole backdrop
            // one flat colour. The window's own scale is always well defined.
            let backingScaleFactor = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            let isDarkAppearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            renderer.setDisplayEnvironment(
                backingScaleFactor: backingScaleFactor,
                isDarkAppearance: isDarkAppearance
            )
        }

        private func updateDrawableSize() {
            let nativeBackingBounds = convertToBacking(bounds)
            let updatedDrawableSize = ArtworkBackdropDrawableSizing.pixelSize(
                forNativeBackingSize: nativeBackingBounds.size,
                scale: drawableScale
            )
            guard drawableSize != updatedDrawableSize else { return }
            drawableSize = updatedDrawableSize
            if isPaused {
                requestSingleFrame()
            }
        }
    }
}
