//
//  FullscreenView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2024-07-27.
//

import SwiftUI
import SDWebImage
import ColorKit
import Combine
import TipKit

struct FullscreenView: View {
    @Environment(ViewModel.self) var viewmodel

    // View
    @State var gradient = [Color(red: 33/255, green: 69/255, blue: 152/255),Color(red: 218/255, green: 62/255, blue: 136/255)]

    // Fullscreen options
    @State var animate = true

    // Button State
    @State var currentHover = HoverOptions.none
    @State var timer = Timer
            .publish(every: BackgroundView.animationDuration, on: .main, in: .common)
            .autoconnect()
    @State var points: ColorSpots = .init()
    @State var showSettingsPopover = false

    enum HoverOptions {
        case playpause
        case showlyrics
        case pauseanimation
        case volumelow
        case volumehigh
        case translate
        case none
        case settings
        case sharing
    }

    @ViewBuilder
    func fullscreenButton(systemName: String, hoverType: HoverOptions, keyEquivalent: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HoverableIcon(systemName: systemName)
        }
        .buttonStyle(FullscreenButtonIconStyle())
        #if os(macOS)
        .onHover { hover in currentHover = hover ? hoverType : .none }
        .keyboardShortcut(keyEquivalent, modifiers: [])
        #endif
    }

    @ViewBuilder func FullscreenButtons() -> some View {
        #if os(macOS)
        let highlightTip = NewSettings()
        #endif
        HStack(alignment: .center, spacing: 6) {
            fullscreenButton(systemName: "speaker.minus", hoverType: .volumelow, keyEquivalent: .downArrow) {
                viewmodel.currentPlayerInstance.decreaseVolume()
            }
//            .glassEffect()
            fullscreenButton(systemName: viewmodel.isPlaying ? "pause" : "play", hoverType: .playpause, keyEquivalent: " ") {
                viewmodel.currentPlayerInstance.togglePlayback()
            }
//            .glassEffect()
            fullscreenButton(systemName: "speaker.plus", hoverType: .volumehigh, keyEquivalent: .upArrow) {
                viewmodel.currentPlayerInstance.increaseVolume()
            }
//            .glassEffect()
        }
        .font(.system(size: 15))
        HStack(alignment: .center, spacing: 5) {
            Button {
                viewmodel.showLyrics.toggle()
            } label: {
                HoverableIcon(systemName: "music.note.list", sideLength: 28, disabled: !viewmodel.showLyrics)

            }
            .buttonStyle(FullscreenButtonIconStyle())
            #if os(macOS)
            .onHover { hover in
                currentHover = hover ? .showlyrics : .none
            }
            .keyboardShortcut("h")
            #endif
            .disabled(viewmodel.currentlyPlayingLyrics.isEmpty)

            Button {
                viewmodel.userDefaultStorage.translate.toggle()
            } label: {
                HoverableIcon(systemName: "translate", sideLength: 28, disabled: !viewmodel.userDefaultStorage.translate)
            }
            .buttonStyle(FullscreenButtonIconStyle())
            #if os(macOS)
            .onHover { hover in
                currentHover = hover ? .translate : .none
            }
            .keyboardShortcut("t")
            #endif
            .disabled(viewmodel.currentlyPlayingLyrics.isEmpty)



            Button {
                animate.toggle()
            } label: {
                HoverableIcon(systemName: "leaf", sideLength: 28, disabled: !animate)
            }
            .buttonStyle(FullscreenButtonIconStyle())
            #if os(macOS)
            .onHover { hover in
                currentHover = hover ? .pauseanimation : .none
            }
            .keyboardShortcut("a")
            #endif

            #if os(macOS)
            Button {
                highlightTip.invalidate(reason: .actionPerformed)
                showSettingsPopover = true
            } label: {
                HoverableIcon(systemName: "gear", sideLength: 28)
            }
            .buttonStyle(FullscreenButtonIconStyle())
            .popoverTip(highlightTip, arrowEdge: .bottom)
            .onHover { hover in
                currentHover = hover ? .settings : .none
            }
            .popover(isPresented: $showSettingsPopover) {
                @Bindable var viewmodel = viewmodel
                VStack(spacing: 7) {
                    Toggle("Animate on startup", isOn: $viewmodel.userDefaultStorage.animateOnStartupFullscreen)
                    Button("Reset to default") {

                    }
                }
                .padding(10)
            }
            #endif
            #if os(macOS)
            if let shareURL = viewmodel.currentPlayerInstance.shareURL(for: viewmodel.currentlyPlaying) {
                ShareLink(item: shareURL) {
                    HoverableIcon(systemName: "square.and.arrow.up.circle.fill", sideLength: 30)
                }
                .imageScale(.large)
                .buttonStyle(FullscreenButtonIconStyle())
                .onHover { hover in
                    currentHover = hover ? .sharing : .none
                }
            }
            #endif
        }
        .font(.system(size: 12))
    }

    /// Album art edge. The same with or without
    /// lyrics: hiding them only glides the art and controls to the middle, as Apple Music does,
    /// instead of also growing them.
    var artworkSide: CGFloat { 550 }

    @ViewBuilder var albumArt: some View {
        VStack {
            Spacer()
            if let artworkImage = viewmodel.artworkImage {
                #if os(macOS)
                Image(nsImage: artworkImage)
                    .resizable()
                    .clipShape(.rect(cornerRadii: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)))
                    .shadow(radius: 5)
                    .frame(width: artworkSide, height: artworkSide)
                #else
                Image(uiImage: artworkImage)
                    .resizable()
                    .clipShape(.rect(cornerRadii: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)))
                    .shadow(radius: 5)
                    .frame(width: artworkSide, height: artworkSide)
                #endif
            }
            else {
                Image(systemName: "music.note.list")
                    .resizable()
                    .shadow(radius: 3)
                    .scaleEffect(0.5)
                    .background(.gray)
                    .clipShape(.rect(cornerRadii: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)))
                    .shadow(radius: 5)
                    .frame(width: artworkSide, height: artworkSide)
            }
            Group {
                Text(verbatim: viewmodel.currentlyPlayingName ?? "")
                    .font(.title)
                    .bold()
                    .padding(.top, 30)
                Text(verbatim: viewmodel.currentlyPlayingArtist ?? "")
                    .font(.title2)
            }
            .frame(height: 35)
            FullscreenButtons()
            .frame(height: 25)
            .buttonStyle(.plain)
            .imageScale(.large)
            .bold()
            Text(displayHoverTooltip())
                .textCase(.uppercase)
                .font(.system(size: 14, weight: .light, design: .monospaced))
                .frame(height: 20)
            Spacer()
        }
    }

    func displayHoverTooltip() -> LocalizedStringKey {
        switch currentHover {
            case .playpause:
                viewmodel.isPlaying ? "Pause (spacebar)" : "Play (spacebar)"
            case .showlyrics:
                viewmodel.showLyrics ? "Hide lyrics (⌘ + H)" : "Show lyrics (⌘ + H)"
            case .pauseanimation:
                animate ? "Pause animations (saves battery) (⌘ + A)" : "Unpause animations (uses battery) (⌘ + A)"
            case .volumelow:
                "Decrease volume by 5 (Down Arrow)"
            case .volumehigh:
                "Increase volume by 5 (Up Arrow)"
            case .none:
                ""
            case .translate:
                viewmodel.userDefaultStorage.translate ? "Hide translations (⌘ + T)" : "Translate lyrics (⌘ + T)"
            case .settings:
                "Display fullscreen options"
            case .sharing:
                "Share Spotify link"
        }
    }

    /// The art and controls gliding to or from the middle: Apple Music's motion, measured from a recording,
    /// is a strong ease-out (full speed at once, a long soft landing) over about a third of a second.
    static let lyricsToggleAnimation = Animation.timingCurve(0.25, 0.6, 0.3, 1, duration: 0.34)

    @ViewBuilder var noLyrics: some View {
        VStack(spacing: 14) {
            Text("No lyrics available")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            VStack(spacing: 8) {
                Button("Mark Song as Instrumental") {
                    viewmodel.markCurrentSongInstrumental()
                }
                .disabled(viewmodel.currentlyPlaying == nil)
                // Looks like the button above either way; the words and a checkmark say it's marked.
                Button {
                    viewmodel.setCurrentAlbumInstrumental(!viewmodel.isCurrentAlbumInstrumental)
                } label: {
                    if viewmodel.isCurrentAlbumInstrumental {
                        HStack(spacing: 6) {
                            Text("Album Marked as Instrumental")
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text("Mark Album as Instrumental")
                    }
                }
                .help(viewmodel.isCurrentAlbumInstrumental ? "Click to unmark this album" : "")
                .disabled(viewmodel.currentAlbumInstrumentalKey == nil)
            }
            .controlSize(.large)
        }
    }

    @ViewBuilder func lyrics(padding: CGFloat) -> some View {
        let state = viewmodel.lyricsState
        ZStack {
            // Scroll view is always fully opaque so it can pre-position silently
            // while the ProgressView is covering it.
            #if os(macOS)
            LyricsNSScrollView(
                lyrics:                  viewmodel.currentlyPlayingLyrics,
                currentIndex:            viewmodel.currentlyPlayingLyricsIndex,
                romanizedLyrics:         viewmodel.romanizedLyrics,
                chineseConversionLyrics: viewmodel.chineseConversionLyrics,
                translatedLyric:         viewmodel.translatedLyric,
                padding:                 padding
            )
            .mask(
                // Plain [.clear, .black, .clear] only hits full opacity at the exact
                // vertical midpoint -- everywhere else, including the active lyric's own
                // anchor point (38% down, see LyricsStyle.anchorFraction), is already partway faded.
                // Harmless for a single-line lyric (uniform dimming), but a wrapped
                // multi-line active lyric spans real vertical range, so its earlier lines
                // sit further from that one fully-opaque point than its last line and read
                // visibly dimmer. Use a wide opaque plateau instead so the whole area a
                // multi-line active lyric can occupy stays fully bright, fading only right
                // at the panel's top/bottom edges.
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.12),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1.0)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            #endif
            // Sits on top of the scroll view, which is already positioned underneath.
            switch state {
            case .displayed, .loading:
                // Reading saved lyrics is too quick for a spinner to be worth showing.
                EmptyView()
            case .searching(let provider):
                searching(provider: provider)
            case .notFound:
                // Like Apple Music: a plain line, with the instrumental choices under it.
                noLyrics
                    .transition(.identity)
            }
        }
        // Only the reveal of the lyrics is animated: the spinner fades away over them.
        .animation(.easeOut(duration: 0.6), value: state == .displayed)
    }

    func searching(provider: String?) -> some View {
        VStack(spacing: 10) {
            ProgressView()
            // Keeps its height while empty, so the spinner doesn't move when the name arrives.
            Text(provider.map { "Searching \($0)…" } ?? " ")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.5))
        }
        .transition(.opacity)
    }

    var body: some View {
        GeometryReader { geo in
            HStack {
                albumArt
                    .frame(minWidth: 0.50*(geo.size.width), maxWidth: viewmodel.canDisplayLyrics ? 0.50*(geo.size.width) : .infinity)
                if viewmodel.canDisplayLyrics {
                    lyrics(padding: 0.5*(geo.size.height))
                        .frame(minWidth: 0.50*(geo.size.width), maxWidth: 0.50*(geo.size.width))
                        // The lyrics recede as they hide (Apple Music blurs and dims them) and come
                        // back once the art has mostly arrived.
                        .transition(.asymmetric(
                            insertion: .modifier(active: LyricsRecede(receded: true), identity: LyricsRecede(receded: false))
                                .animation(.timingCurve(0.25, 0.6, 0.3, 1, duration: 0.35).delay(0.1)),
                            removal: .modifier(active: LyricsRecede(receded: true), identity: LyricsRecede(receded: false))
                                .animation(.easeInOut(duration: 0.2).delay(0.02))))
                }
            }
            .animation(Self.lyricsToggleAnimation, value: viewmodel.canDisplayLyrics)
            // The shrink that goes with the lyrics' blur and fade.
            .onChange(of: viewmodel.showLyrics) { _, shows in
                NonScrollableScrollView.current?.recede(hiding: !shows)
            }
        }
        .background {
            BackgroundView(colors: $gradient, timer: $timer, points: $points)
        }
        .onAppear {
            if !viewmodel.userDefaultStorage.animateOnStartupFullscreen {
                animate = false
            }
            do {
                try Tips.configure()
            }
            catch {
                print("Error configuring tips: \(error)")
            }
        }
        .task(id: viewmodel.artworkImage) {
            print("NEW ARTWORK")
            if let artworkImage = viewmodel.artworkImage, let dominantColors = try? artworkImage.dominantColors(with: .best, algorithm: .kMeansClustering) {
                gradient = dominantColors.map({adjustedColor($0)})
            }
        }
    }

    #if os(macOS)
    typealias PlatformColor = NSColor
    #else
    typealias PlatformColor = UIColor
    #endif

    func adjustedColor(_ color: PlatformColor) -> Color {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0

        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        brightness = max(brightness - 0.2, 0.1)
        if saturation < 0.9 {
            saturation = max(0.1, saturation * 3)
        }
    #if os(macOS)
        let modifiedColor = NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha)
        return Color(modifiedColor)
    #else
        let modifiedColor = UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha)
        return Color(modifiedColor)
    #endif
    }
}

/// How the lyrics look while they are on their way out or in: soft and dim, as if receding into the
/// screen. Deliberately no scale: animating a scale on the lyrics view makes the render server
/// rasterise every glyph again at each new size, every frame, which dropped a third of the frames
/// of the art's glide. Blur and opacity are cheap.
struct LyricsRecede: ViewModifier {
    let receded: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: receded ? 14 : 0)
            .opacity(receded ? 0 : 1)
    }
}
