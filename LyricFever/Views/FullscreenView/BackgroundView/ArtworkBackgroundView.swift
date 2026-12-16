//
//  ArtworkBackgroundView.swift
//  Lyric Fever
//

#if os(macOS)
import SwiftUI
import MetalKit

struct ArtworkBackgroundView: NSViewRepresentable {
    let artwork: NSImage?
    let isPlaying: Bool

    func makeNSView(context: Context) -> ArtworkBackgroundMTKView {
        ArtworkBackgroundMTKView()
    }

    func updateNSView(_ view: ArtworkBackgroundMTKView, context: Context) {
        view.update(artwork: artwork, isPlaying: isPlaying)
    }
}

/// 30 fps while playing and visible; otherwise draws only when something changes.
final class ArtworkBackgroundMTKView: MTKView, MTKViewDelegate {
    private var renderer: ArtworkBackgroundRenderer?
    private var artwork: NSImage?
    private var isPlaying = false
    private var lastFrame: CFTimeInterval?
    private var occlusionObserver: NSObjectProtocol?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 30
        // The image is very soft, so one pixel per point is plenty.
        autoResizeDrawable = false
        if let device {
            renderer = ArtworkBackgroundRenderer(device: device, outputFormat: colorPixelFormat)
        }
        delegate = self
        updateDrawingMode()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    func update(artwork: NSImage?, isPlaying: Bool) {
        if artwork !== self.artwork {
            self.artwork = artwork
            renderer?.setArtwork(artwork)
        }
        self.isPlaying = isPlaying
        updateDrawingMode()
        needsDisplay = true
    }

    private func updateDrawingMode() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        let animate = visible && (isPlaying || renderer?.isCrossfading == true)
        if animate == isPaused { lastFrame = nil }
        enableSetNeedsDisplay = !animate
        isPaused = !animate
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateDrawingMode() }
            }
        }
        updateDrawingMode()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width >= 1, newSize.height >= 1 {
            drawableSize = newSize
            needsDisplay = true
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let renderer, let drawable = currentDrawable else { return }
        let now = CACurrentMediaTime()
        // A crossfade still has to progress on its first frame.
        let delta = isPaused ? 0 : Float(min(now - (lastFrame ?? now - 1.0 / 30), 0.1))
        lastFrame = now
        renderer.render(into: drawable.texture, delta: delta, present: drawable)
        if !isPaused && !isPlaying && !renderer.isCrossfading { updateDrawingMode() }
    }
}
#endif
