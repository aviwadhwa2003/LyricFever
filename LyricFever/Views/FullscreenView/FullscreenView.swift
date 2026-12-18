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
import Translation

struct FullscreenView: View {
    @Environment(ViewModel.self) var viewmodel

    // Button State
    @State var currentHover = HoverOptions.none
    @Environment(\.appearsActive) var appearsActive
    /// The Search popover's fields and results, kept here so they survive the popover closing.
    @State var searchSession = SearchSession()
    @State var volumeBeforeMute = 50
    /// The window's width, so the toolbar can shrink its volume slider in a narrow window.
    @State var supportedLanguages: [Locale.Language] = []

    enum HoverOptions {
        case playpause
        case volumelow
        case volumehigh
        case rewind
        case forward
        case none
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

    /// Album art edge at scale 1 (the layout was designed at this size). The same with or without
    /// lyrics: hiding them only glides the art and controls to the middle, as Apple Music does,
    /// instead of also growing them.
    /// The portrait lyrics pane's distance from the window's top edge.
    @State private var portraitLyricsTop: CGFloat = 0

    var artworkSide: CGFloat { 550 }

    /// Height of the title, progress bar, controls and hint under the art, at scale 1.
    static let belowArtHeight: CGFloat = 215

    /// How much of a shrink the title, artist line, times and transport buttons follow. They stay
    /// readable: at 0 they would never shrink, at 1 they would shrink as fast as the art and lyrics.
    static let controlShrink: CGFloat = 0.3

    /// Scale for the text and buttons under the art, given the layout scale: they grow with it,
    /// but shrink only a fraction as fast.
    func controlScale(for scale: CGFloat) -> CGFloat {
        scale >= 1 ? scale : 1 - Self.controlShrink * (1 - scale)
    }

    /// The most the layout scale can be from the window's width alone.
    private func widthScale(in size: CGSize) -> CGFloat {
        return size.width / 2 / (artworkSide + 206)
    }

    /// Rounded to steps so a live resize doesn't re-lay-out the lyrics every pixel.
    private func quantised(_ raw: CGFloat) -> CGFloat {
        min(max((raw * 40).rounded() / 40, 0.3), 2.0)
    }

    /// How much to scale the album art for a window of this size; the text and buttons under it
    /// follow `controlScale`. 1 is the size the layout was designed at (a 1512x982 screen). The
    /// art has to fit the window, so it follows the smaller of the width and height limits.
    func layoutScale(in size: CGSize) -> CGFloat {
        // Height = art + margins (scale with the layout) + the controls block (scales with controlScale).
        let k = Self.controlShrink
        let atOrAboveOne = size.height / (artworkSide + 120 + Self.belowArtHeight)
        let belowOne = (size.height - Self.belowArtHeight * (1 - k)) / (artworkSide + 120 + Self.belowArtHeight * k)
        let byHeight = atOrAboveOne >= 1 ? atOrAboveOne : belowOne
        return quantised(min(widthScale(in: size), byHeight))
    }

    /// How much to scale the lyric text. Only the window's width matters: the lyrics scroll, so a
    /// shorter window just shows fewer lines, and shrinking the text there would only make it
    /// harder to read.
    func lyricScale(in size: CGSize) -> CGFloat {
        quantised(widthScale(in: size))
    }

    /// The lyric scale when the lyrics take the whole window width (the narrow layout) instead of half.
    func narrowLyricScale(in size: CGSize) -> CGFloat {
        quantised(size.width / (artworkSide + 206))
    }

    /// Whether the window is narrow enough for the portrait layout. Only with lyrics showing: without
    /// them the single column of art and controls already suits a narrow window.
    func isNarrow(_ size: CGSize) -> Bool {
        viewmodel.canDisplayLyrics && size.width < NarrowPlayerLayout<EmptyView, EmptyView, EmptyView>.switchWidth
    }

    @ViewBuilder func songControls(spacing: CGFloat = 28, iconScale: CGFloat = 1) -> some View {
        HStack(spacing: spacing) {
            Button { viewmodel.currentPlayerInstance.rewind() } label: {
                Image(systemName: "backward.fill").font(.system(size: 26 * iconScale))
            }
            .onHover { currentHover = $0 ? .rewind : .none }
            Button { viewmodel.togglePlayback() } label: {
                Image(systemName: viewmodel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 36 * iconScale))
                    .frame(width: 40 * iconScale)
                    .contentTransition(.symbolEffect(.replace, options: .speed(2)))
            }
            .onHover { currentHover = $0 ? .playpause : .none }
            .keyboardShortcut(" ", modifiers: [])
            Button { viewmodel.currentPlayerInstance.forward() } label: {
                Image(systemName: "forward.fill").font(.system(size: 26 * iconScale))
            }
            .onHover { currentHover = $0 ? .forward : .none }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    /// Whether the current lyrics carry per-word timings (shown as the badge under the progress bar).
    var isWordSynced: Bool {
        viewmodel.currentlyPlayingLyrics.contains { $0.wordTimings?.isEmpty == false }
    }

    @ViewBuilder var progressBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let liveTime = viewmodel.currentTimeValue(for: context.date)
            VStack(spacing: 6) {
                ProgressView(value: min(liveTime, Double(max(viewmodel.duration, 1))), total: Double(max(viewmodel.duration, 1)))
                    .progressViewStyle(ColoredThinProgressViewStyle(color: .white, thickness: 6))
                    .frame(height: 6)
                HStack {
                    Text(viewmodel.formattedCurrentTime(for: context.date))
                    Spacer()
                    Text(viewmodel.formattedDuration)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .overlay {
                    // Where Apple Music shows its "Dolby" badge: centred under the progress bar, in grey.
                    if isWordSynced {
                        Text("Word synced ✨")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(viewmodel.currentVolume) },
            set: { newValue in
                viewmodel.currentPlayerInstance.setVolume(to: newValue)
                viewmodel.currentVolume = Int(newValue)
            }
        )
    }

    /// Whether translation, romanization or Chinese conversion is on, for the translation button's selected look.
    var translationOptionActive: Bool {
        let settings = viewmodel.userDefaultStorage
        return settings.translate || settings.romanize || settings.chinesePreference != 0
    }

    func toggleMute() {
        let player = viewmodel.currentPlayerInstance
        if viewmodel.currentVolume == 0 {
            let restore = volumeBeforeMute > 0 ? volumeBeforeMute : 50
            player.setVolume(to: Double(restore))
            viewmodel.currentVolume = restore
        } else {
            volumeBeforeMute = viewmodel.currentVolume
            player.setVolume(to: 0)
            viewmodel.currentVolume = 0
        }
    }

    /// The translation menu's icon: a spinner while lyrics are being translated, the selected look while an
    /// option is on.
    @ViewBuilder var translationLabel: some View {
        if viewmodel.userDefaultStorage.translate && viewmodel.isFetchingTranslation {
            ProgressView()
                .controlSize(.small)
                .frame(width: 31)
        } else if translationOptionActive {
            Image(nsImage: Self.selectedToolbarImage("translate", windowActive: appearsActive))
                .accessibilityLabel("Translation, on")
        } else {
            Label("Translation", systemImage: "translate")
        }
    }

    /// A toolbar menu can't be given a toggle's selected look, so this draws it: a white symbol on an
    /// accent-coloured disc, grey while the window is in the background.
    static func selectedToolbarImage(_ symbol: String, windowActive: Bool) -> NSImage {
        NSImage(size: NSSize(width: 31, height: 28), flipped: false) { rect in
            (windowActive ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
                image.draw(at: NSPoint(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2),
                           from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
    }

    /// The controls, in the window's own toolbar, so their glass, shapes and selected look are the system's.
    @ToolbarContentBuilder var windowToolbar: some ToolbarContent {
        // With the title removed, items would start at the traffic lights.
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                toggleMute()
            } label: {
                Image(systemName: viewmodel.currentVolume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(viewmodel.currentVolume)/100)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 26)
            }
            .help("Mute")
            Slider(value: volumeBinding, in: 0...100) { Text("Volume") }
                .labelsHidden()
                .tint(.secondary)
                .frame(width: 100)
        }
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: Bindable(viewmodel).showLyrics) {
                Label("Lyrics", systemImage: "music.note.list")
            }
            .help(viewmodel.showLyrics ? "Hide lyrics (⌘H)" : "Show lyrics (⌘H)")
            Menu {
                TranslationOptionsContent(supportedLanguages: supportedLanguages)
            } label: {
                translationLabel
            }
            .menuIndicator(.hidden)
            .help("Translation settings")
            Button {
                viewmodel.showFullscreenSearch = true
            } label: {
                Label("Search", systemImage: "magnifyingglass")
            }
            .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
            .help("Search for lyrics (⌘F)")
            .popover(isPresented: Bindable(viewmodel).showFullscreenSearch, arrowEdge: .bottom) {
                SearchWindow(isPopover: true, sharedSession: searchSession)
                    .frame(width: 700, height: 500)
                    .environment(viewmodel)
            }
        }
    }

    /// The album art at its design size; the caller scales it.
    @ViewBuilder var artworkView: some View {
            if let artworkImage = viewmodel.artworkImage {
                #if os(macOS)
                Image(nsImage: artworkImage)
                    .resizable()
                    .clipShape(.rect(cornerRadii: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)))
                    .shadow(radius: 5)
                    .frame(width: artworkSide, height: artworkSide)
                    .scaleEffect(viewmodel.isPlaying ? 1 : 0.88)
                    .animation(.bouncy(duration: 0.45, extraBounce: 0.05), value: viewmodel.isPlaying)
                #else
                Image(uiImage: artworkImage)
                    .resizable()
                    .clipShape(.rect(cornerRadii: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)))
                    .shadow(radius: 5)
                    .frame(width: artworkSide, height: artworkSide)
                    .scaleEffect(viewmodel.isPlaying ? 1 : 0.88)
                    .animation(.bouncy(duration: 0.45, extraBounce: 0.05), value: viewmodel.isPlaying)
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
                    .scaleEffect(viewmodel.isPlaying ? 1 : 0.88)
                    .animation(.bouncy(duration: 0.45, extraBounce: 0.05), value: viewmodel.isPlaying)
            }
    }

    /// Title, artist line, progress bar, controls and hint, at their design width and height.
    @ViewBuilder var belowArt: some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: viewmodel.currentlyPlayingName ?? "")
                    .font(.title)
                    .bold()
                    // Pure white: the default label colour is white at 85%, which reads as grey over
                    // the artwork background.
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(verbatim: artistAlbumLine)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
            progressBar
                .padding(.top, 14)
            songControls()
                .padding(.top, 14)
            Text(isPlaybackHover ? displayHoverTooltip() : "")
                .textCase(.uppercase)
                .font(.system(size: 14, weight: .light, design: .monospaced))
                .frame(maxWidth: .infinity)
                .frame(height: 20)
                .padding(.top, 6)
        }
    }

    /// The header's cover, drawn at its real size (not the big art scaled down), so its corners stay
    /// exactly `coverCornerRadius` and it doesn't take on the big art's pause bounce.
    @ViewBuilder var narrowCover: some View {
        let side = NarrowPlayerLayout<EmptyView, EmptyView, EmptyView>.coverSide
        let shape = RoundedRectangle(cornerRadius: NarrowPlayerLayout<EmptyView, EmptyView, EmptyView>.coverCornerRadius, style: .continuous)
        Group {
            if let artworkImage = viewmodel.artworkImage {
                #if os(macOS)
                Image(nsImage: artworkImage).resizable()
                #else
                Image(uiImage: artworkImage).resizable()
                #endif
            } else {
                Image(systemName: "music.note.list").resizable().scaledToFit().padding(side * 0.25)
                    .background(.gray)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .shadow(radius: 3)
        // The same pause/play bounce as the big art.
        .scaleEffect(viewmodel.isPlaying ? 1 : 0.88)
        .animation(.bouncy(duration: 0.45, extraBounce: 0.05), value: viewmodel.isPlaying)
    }

    /// The narrow layout's header: a small cover with the title and artist beside it.
    @ViewBuilder var narrowHeader: some View {
        HStack(spacing: 14) {
            narrowCover
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: viewmodel.currentlyPlayingName ?? "")
                    .font(.title2)
                    .bold()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(verbatim: [viewmodel.currentlyPlayingArtist, viewmodel.currentAlbumName]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    /// The narrow layout's bottom block: the progress bar, then larger transport buttons.
    @ViewBuilder var narrowControls: some View {
        VStack(spacing: 20) {
            progressBar
            songControls(spacing: 48, iconScale: 1.15)
        }
    }

    /// The art scaled by `scale`, with the text and buttons under it at `controlScale(for:)`,
    /// laid out to the art's width.
    @ViewBuilder func albumArt(scale: CGFloat) -> some View {
        let side = artworkSide * scale
        let cs = controlScale(for: scale)
        VStack(alignment: .leading, spacing: 0) {
            artworkView
                .scaleEffect(scale)
                .frame(width: side, height: side)
            belowArt
                .frame(width: side / cs, height: Self.belowArtHeight, alignment: .top)
                .scaleEffect(cs, anchor: .top)
                .frame(width: side, height: Self.belowArtHeight * cs, alignment: .top)
        }
    }

    var isPlaybackHover: Bool {
        switch currentHover {
            case .playpause, .rewind, .forward: true
            default: false
        }
    }

    var artistAlbumLine: String {
        [viewmodel.currentlyPlayingArtist, viewmodel.currentAlbumName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
    }

    func displayHoverTooltip() -> LocalizedStringKey {
        switch currentHover {
            case .playpause:
                viewmodel.isPlaying ? "Pause (spacebar)" : "Play (spacebar)"
            case .volumelow:
                "Decrease volume by 5 (Down Arrow)"
            case .volumehigh:
                "Increase volume by 5 (Up Arrow)"
            case .rewind:
                "Previous track"
            case .forward:
                "Next track"
            case .none:
                ""
        }
    }

    /// The art and controls gliding to or from the middle: Apple Music's motion, measured from a recording,
    /// is a strong ease-out (full speed at once, a long soft landing) over about a third of a second.
    static let lyricsToggleAnimation = Animation.timingCurve(0.25, 0.6, 0.3, 1, duration: 0.34)

    /// `overscan` is how far above the pane the lyrics view reaches (a mask hides it). AppKit only draws
    /// what is inside a scroll view's visible rect, and on a line change the view jumps to its new
    /// position at once while the lines slide there from their old ones: the outgoing lyric, whose upper
    /// rows now sit above the portrait pane, would have nothing drawn and vanish instead of sliding up.
    /// The window's top edge limits what is drawn, so the portrait pane reaches up to it.
    @ViewBuilder func lyrics(padding: CGFloat, scale: CGFloat, topAnchorOffset: CGFloat? = nil, overscan: CGFloat = 0) -> some View {
        let lyricsEmpty = viewmodel.currentlyPlayingLyrics.isEmpty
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
                padding:                 padding + overscan,
                // [word-sync] The player clock includes a 400ms lead while fullscreen is open so
                // line-change animations land on time; word highlighting should follow the actual audio.
                isPlaying:               viewmodel.isPlaying,
                currentTimeMS:           { viewmodel.currentTimeValue(for: Date()) - (viewmodel.animatedDisplay ? 400 : 0) },
                scale:                   scale,
                topAnchorOffset:         topAnchorOffset.map { $0 + overscan }
            )
            .mask {
              if let topAnchorOffset {
                // Fixed-size fades for a pane whose height varies: the active line sits just under the top
                // edge, so a fade proportional to the height would dim it in a tall window. The top one
                // spans the single row of the previous lyric kept at the very top, fading it out upwards.
                VStack(spacing: 0) {
                    Color.clear.frame(height: overscan)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 30 * scale)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 44)
                }
              } else {
                // Plain [.clear, .black, .clear] only hits full opacity at the exact
                // vertical midpoint -- everywhere else, including the active lyric's own
                // anchor point (38% down, see scrollToCenter), is already partway faded.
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
              }
            }
            // Reaches above the pane by `overscan` (the mask above hides it); the layout still sees the pane.
            .padding(.top, -overscan)
            .allowsHitTesting(overscan == 0)
            #endif
            // ProgressView sits on top and fades out once lyrics are ready,
            // revealing the already-positioned scroll view underneath.
            if lyricsEmpty {
                if viewmodel.lyricsIsEmptyPostLoad && !viewmodel.isFetching {
                    // Like Apple Music: a plain line, not a disabled button. It waits a moment before showing, so
                    // the instant between one song and the next (when the old song's "no lyrics" is still set
                    // while the saved lyrics load) never flashes it.
                    Text("No lyrics available")
                        .font(.system(size: max(15, 26 * scale), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .transition(.opacity.animation(.easeIn(duration: 0.3).delay(0.6)))
                } else {
                    ProgressView()
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.6), value: lyricsEmpty)
    }

    var body: some View {
        GeometryReader { geo in
            if isNarrow(geo.size) {
                // The toolbar reaches down into the titlebar to centre on the window controls; keep the
                // header clear of it, whatever the titlebar's height is.
                let toolbarBottom = viewmodel.windowControlsCenterY + 19
                NarrowPlayerLayout(headerTopPadding: toolbarBottom + 8 - geo.safeAreaInsets.top) {
                    narrowHeader
                } lyrics: {
                    lyrics(padding: 0.5*(geo.size.height), scale: narrowLyricScale(in: geo.size), topAnchorOffset: 0,
                           overscan: min(max(0, portraitLyricsTop), 400))
                        .padding(.horizontal, 8)
                        // How far down the window the pane starts: how much room there is above it to draw in.
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { portraitLyricsTop = $0 }
                        // The pane's top edge is the top of the previous lyric's last row, so the gap
                        // under the header is the pane's own.
                        .padding(.top, NarrowPlayerLayout<EmptyView, EmptyView, EmptyView>.lyricsGap)
                } controls: {
                    narrowControls
                }
            } else {
                let scale = layoutScale(in: geo.size)
                HStack(spacing: 0) {
                    albumArt(scale: scale)
                        .frame(width: viewmodel.canDisplayLyrics ? 0.50*(geo.size.width) : geo.size.width, height: geo.size.height)
                    if viewmodel.canDisplayLyrics {
                        lyrics(padding: 0.5*(geo.size.height), scale: lyricScale(in: geo.size))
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
        }
        #if os(macOS)
        .toolbar { windowToolbar }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        // Stays put in full screen, rather than sliding in with the title bar.
        .windowToolbarFullScreenVisibility(.visible)
        .focusedSceneValue(\.fullscreenControls, FullscreenControls(
            showLyrics: viewmodel.showLyrics,
            canSearch: viewmodel.userDefaultStorage.hasOnboarded,
            canAdjustVolume: !viewmodel.showFullscreenSearch,
            toggleLyrics: { viewmodel.showLyrics.toggle() },
            search: { viewmodel.showFullscreenSearch = true },
            adjustVolume: { viewmodel.adjustVolume(by: $0) }))
        #endif
        .task {
            supportedLanguages = await Task.detached {
                await LanguageAvailability().supportedLanguages
            }.value
        }
        .background {
            #if os(macOS)
            ArtworkBackgroundView(artwork: viewmodel.artworkImage, isPlaying: viewmodel.isPlaying)
                .ignoresSafeArea()
            #endif
        }
        .onAppear {
            if !viewmodel.isStopped {
                viewmodel.currentVolume = viewmodel.currentPlayerInstance.volume
            }
        }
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
