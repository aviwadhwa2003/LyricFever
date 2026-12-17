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
    private var isPlaying = false
    private var occlusionObserver: NSObjectProtocol?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        textureLoader = device.map { MTKTextureLoader(device: $0) }
        super.init(frame: .zero)
        wantsLayer = true
        guard let device,
              let pipeline = try? Backdrop.NowPlayingBackdropPipeline(device: device, configuration: configuration),
              let view = try? Backdrop.ArtworkGradientMetalView(frame: .zero, device: device, pipeline: pipeline,
                                                                drawableScale: configuration.drawableScale)
        else { return }
        view.autoresizingMask = [.width, .height]
        view.frame = bounds
        addSubview(view)
        metalView = view
        view.setFallbackArtwork(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    func update(artwork: NSImage?, isPlaying: Bool) {
        if artwork !== self.artwork {
            self.artwork = artwork
            loadArtwork(artwork)
        }
        self.isPlaying = isPlaying
        updateRenderingState()
    }

    private func loadArtwork(_ image: NSImage?) {
        artworkGeneration &+= 1
        let generation = artworkGeneration
        guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let textureLoader else {
            metalView?.setFallbackArtwork(animated: true)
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
        preparationQueue.async { [weak self] in
            let prepared = Backdrop.ArtworkBackdropImageProcessor.prepare(cgImage, maximumDimension: dimension)
            let texture = prepared.flatMap { try? textureLoader.newTexture(cgImage: $0.image, options: options) }
            DispatchQueue.main.async {
                guard let self, self.artworkGeneration == generation else { return }
                if let prepared, let texture {
                    self.metalView?.setArtworkTexture(texture, averageLuminosity: prepared.averageLuminosity, animated: true)
                } else {
                    self.metalView?.setFallbackArtwork(animated: true)
                }
            }
        }
    }

    private func updateRenderingState() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        metalView?.setPreferredFramesPerSecond(
            Backdrop.ArtworkGradientRenderingPolicy.preferredFramesPerSecond(
                screenMaximumFramesPerSecond: window?.screen?.maximumFramesPerSecond))
        metalView?.setRenderingState(isFrameRenderingAllowed: visible, isContinuousRenderingEnabled: visible && isPlaying)
        if visible { metalView?.requestSingleFrame() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRenderingState() }
            }
        }
        updateRenderingState()
    }
}
#endif
