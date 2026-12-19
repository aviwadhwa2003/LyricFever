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

    func makeNSView(context: Context) -> ArtworkBackgroundHostView {
        ArtworkBackgroundHostView()
    }

    func updateNSView(_ view: ArtworkBackgroundHostView, context: Context) {
        view.update(artwork: artwork, isPlaying: isPlaying)
    }
}

/// Hosts LyricsX's Now Playing backdrop (see the LyricsXBackdrop folder): feeds it the cover and
/// keeps it drawing only while the window is visible and music is playing.
final class ArtworkBackgroundHostView: NSView {
    private typealias Backdrop = AppleMusicLyrics
    private var metalView: Backdrop.ArtworkGradientMetalView?
    private let textureLoader: MTKTextureLoader?
    private let configuration = Backdrop.NowPlayingBackdropConfiguration()
    private let preparationQueue = DispatchQueue(label: "ArtworkBackground.prepare", qos: .userInitiated)
    private var artwork: NSImage?
    private var artworkGeneration: UInt64 = 0
    private var currentTexture: (texture: MTLTexture, luminosity: Float)?
    private var isPlaying = false
    /// Whether the window was visible at the last look, to notice it becoming visible again.
    private var wasVisible = false
    private var hasReceivedArtwork = false
    private var windowObservers: [NSObjectProtocol] = []
    /// Kept when the view is replaced, so the shapes stay the same.
    private var pipeline: Backdrop.NowPlayingBackdropPipeline?
    private var windowWasClosed = false

    init() {
        let device = MTLCreateSystemDefaultDevice()
        textureLoader = device.map { MTKTextureLoader(device: $0) }
        super.init(frame: .zero)
        wantsLayer = true
        pipeline = device.flatMap { try? Backdrop.NowPlayingBackdropPipeline(device: $0, configuration: configuration) }
        installMetalView()
    }

    private func installMetalView() {
        guard let device = textureLoader?.device, let pipeline,
              let view = try? Backdrop.ArtworkGradientMetalView(frame: .zero, device: device, pipeline: pipeline,
                                                                drawableScale: configuration.drawableScale)
        else { return }
        metalView?.removeFromSuperview()
        view.autoresizingMask = [.width, .height]
        view.frame = bounds
        addSubview(view)
        metalView = view
        view.setFallbackArtwork(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
    }

    func update(artwork: NSImage?, isPlaying: Bool) {
        let wasContinuous = isContinuous
        self.isPlaying = isPlaying
        updateRenderingState()
        if artwork !== self.artwork || !hasReceivedArtwork {
            // A new view (the window was just opened) has nothing to show yet, and preparing a 128pt
            // texture is quick, so the first cover is loaded before the first frame: no grey frame
            // that then jumps to the cover's colours.
            let firstLoad = !hasReceivedArtwork
            hasReceivedArtwork = true
            self.artwork = artwork
            loadArtwork(artwork, synchronously: firstLoad)
        } else if wasContinuous, !isContinuous {
            snapToCurrentArtwork()
        }
    }

    /// Whether the backdrop is animating: visible and playing. The animation clock (and so every
    /// cross-fade) only runs then.
    private var isContinuous: Bool {
        (window?.occlusionState.contains(.visible) ?? false) && isPlaying
    }

    private func loadArtwork(_ image: NSImage?, synchronously: Bool = false) {
        artworkGeneration &+= 1
        let generation = artworkGeneration
        guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let textureLoader else {
            currentTexture = nil
            metalView?.setFallbackArtwork(animated: isContinuous)
            return
        }
        let dimension = configuration.artworkDimension
        // The look expects gamma-encoded values, top-left origin and a private read-only texture.
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
        ]
        func prepare() -> (prepared: Backdrop.PreparedArtworkBackdrop, texture: MTLTexture)? {
            guard let prepared = Backdrop.ArtworkBackdropImageProcessor.prepare(cgImage, maximumDimension: dimension),
                  let texture = try? textureLoader.newTexture(cgImage: prepared.image, options: options)
            else { return nil }
            return (prepared, texture)
        }
        func apply(_ result: (prepared: Backdrop.PreparedArtworkBackdrop, texture: MTLTexture)?, animated: Bool) {
            if let result {
                currentTexture = (result.texture, result.prepared.averageLuminosity)
                // A paused clock would hold a cross-fade at its first frame, so a paused view
                // cuts straight to the new cover (LyricsX does the same).
                metalView?.setArtworkTexture(result.texture, averageLuminosity: result.prepared.averageLuminosity,
                                             animated: animated)
            } else {
                currentTexture = nil
                metalView?.setFallbackArtwork(animated: animated)
            }
        }
        if synchronously {
            apply(prepare(), animated: false)
            return
        }
        preparationQueue.async { [weak self] in
            let result = prepare()
            DispatchQueue.main.async {
                guard let self, self.artworkGeneration == generation else { return }
                self.updateRenderingState()
                apply(result, animated: self.isContinuous)
            }
        }
    }

    /// Playback just paused: finish any cross-fade in flight at once, as the frozen clock never would.
    private func snapToCurrentArtwork() {
        if let currentTexture {
            metalView?.setArtworkTexture(currentTexture.texture, averageLuminosity: currentTexture.luminosity, animated: false)
        } else {
            metalView?.setFallbackArtwork(animated: false)
        }
    }

    private func updateRenderingState() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        // Once its window has been closed, an MTKView never draws by itself again: it stays unpaused,
        // but its display link is gone. A window that comes back gets a new view.
        if visible, windowWasClosed {
            windowWasClosed = false
            installMetalView()
        }
        metalView?.setPreferredFramesPerSecond(
            Backdrop.ArtworkGradientRenderingPolicy.preferredFramesPerSecond(
                screenMaximumFramesPerSecond: window?.screen?.maximumFramesPerSecond))
        metalView?.setRenderingState(isFrameRenderingAllowed: visible, isContinuousRenderingEnabled: visible && isPlaying)
        if visible {
            // The window has just (re)opened: show the latest cover as it is, with no cross-fade from
            // whatever was last drawn before it closed (a fade can't run while the window is hidden),
            // and draw it right away. Only when a cover is loaded: otherwise one is still on its way.
            if !wasVisible, hasReceivedArtwork, currentTexture != nil || artwork == nil {
                snapToCurrentArtwork()
            }
            metalView?.requestSingleFrame()
        }
        wasVisible = visible
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        if let window {
            windowObservers = [
                NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateRenderingState() }
                },
                NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.windowWasClosed = true
                        // A reopened window must count as newly visible, to show the current cover.
                        self?.wasVisible = false
                    }
                },
            ]
        }
        updateRenderingState()
    }
}
#endif
