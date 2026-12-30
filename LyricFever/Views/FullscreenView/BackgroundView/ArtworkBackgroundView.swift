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
    /// Live audio levels for the backdrop to react to (see `ArtworkBackdropFrameContext.spectrum`).
    var spectrum: SIMD4<Float> = .zero

    func makeNSView(context: Context) -> ArtworkBackgroundHostView {
        ArtworkBackgroundHostView()
    }

    func updateNSView(_ view: ArtworkBackgroundHostView, context: Context) {
        view.update(artwork: artwork, isPlaying: isPlaying, spectrum: spectrum)
    }
}

/// Hosts LyricsX's Now Playing backdrop (see the LyricsXBackdrop folder): feeds it the cover and
/// animates it only while the window is visible and music is playing.
///
/// Only keep this in the hierarchy while its window is open. An MTKView never draws by itself again
/// once its window has been closed, and it goes on showing its last frame.
final class ArtworkBackgroundHostView: NSView {
    private typealias Backdrop = AppleMusicLyrics
    /// One variant per launch, so the shapes are the same each time the window is reopened.
    private static let meshVariant = Int.random(in: 0 ..< Backdrop.ArtworkBackdropMeshPresets.variantCount)

    private var metalView: Backdrop.ArtworkGradientMetalView?
    private let textureLoader: MTKTextureLoader?
    private let artworkDimension: Int
    private let preparationQueue = DispatchQueue(label: "ArtworkBackground.prepare", qos: .userInitiated)
    private var artwork: NSImage?
    private var artworkGeneration: UInt64 = 0
    private var isPlaying = false
    private var occlusionObserver: NSObjectProtocol?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        textureLoader = device.map { MTKTextureLoader(device: $0) }
        let configuration = Backdrop.NowPlayingBackdropConfiguration(meshVariant: Self.meshVariant)
        artworkDimension = configuration.artworkDimension
        super.init(frame: .zero)
        wantsLayer = true
        guard let device,
              let pipeline = try? Backdrop.NowPlayingBackdropPipeline(device: device, configuration: configuration),
              let view = try? Backdrop.ArtworkGradientMetalView(frame: .zero, device: device, pipeline: pipeline,
                                                                drawableScale: configuration.drawableScale)
        else { return }
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        metalView = view
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        occlusionObserver.map(NotificationCenter.default.removeObserver)
    }

    func update(artwork: NSImage?, isPlaying: Bool, spectrum: SIMD4<Float>) {
        metalView?.setSpectrum(spectrum)
        self.isPlaying = isPlaying
        updateRenderingState()
        guard artwork !== self.artwork || artworkGeneration == 0 else { return }
        // The first cover is loaded on the spot, so it is there before the window is shown.
        // Preparing a 128pt texture is quick.
        let isFirstLoad = artworkGeneration == 0
        self.artwork = artwork
        loadArtwork(artwork, synchronously: isFirstLoad)
    }

    private var isVisible: Bool { window?.occlusionState.contains(.visible) ?? false }

    /// Whether the backdrop is animating: visible and playing. The animation clock (and so every
    /// cross-fade) only runs then.
    private var isContinuous: Bool { isVisible && isPlaying }

    private func loadArtwork(_ image: NSImage?, synchronously: Bool) {
        artworkGeneration &+= 1
        let generation = artworkGeneration
        guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let textureLoader else {
            metalView?.setFallbackArtwork(animated: isContinuous)
            return
        }
        let dimension = artworkDimension
        // The look expects gamma-encoded values, top-left origin and a private read-only texture.
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
        ]
        func prepare() -> MTLTexture? {
            guard let prepared = Backdrop.ArtworkBackdropImageProcessor.prepare(cgImage, maximumDimension: dimension),
                  let texture = try? textureLoader.newTexture(cgImage: prepared, options: options)
            else { return nil }
            return texture
        }
        if synchronously {
            show(prepare())
            return
        }
        preparationQueue.async { [weak self] in
            let result = prepare()
            DispatchQueue.main.async {
                guard let self, self.artworkGeneration == generation else { return }
                self.show(result)
            }
        }
    }

    /// Cross-fades to the cover while animating, and otherwise cuts to it: a paused clock would hold
    /// a cross-fade at its first frame.
    private func show(_ cover: MTLTexture?) {
        if let cover {
            metalView?.setArtworkTexture(cover, animated: isContinuous)
        } else {
            metalView?.setFallbackArtwork(animated: isContinuous)
        }
    }

    private func updateRenderingState() {
        metalView?.setAnimating(isContinuous)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        occlusionObserver.map(NotificationCenter.default.removeObserver)
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRenderingState() }
            }
        }
        updateRenderingState()
    }
}
#endif
