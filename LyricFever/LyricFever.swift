//
//  SpotifyLyricsInMenubarApp.swift
//  SpotifyLyricsInMenubar
//
//  Created by Avi Wadhwa on 26/07/23.
//

import SwiftUI
import Translation
import LaunchAtLogin

extension NSScreen {
    static var mainWidth: CGFloat {
        NSScreen.main?.frame.width ?? 1920
    }
    static var mainHeight: CGFloat {
        NSScreen.main?.frame.height ?? 1080
    }
}

#if os(macOS)
/// Lets the fullscreen window use the green button for full screen.
///
/// Lyric Fever is an `LSUIElement` agent, and AppKit never makes a background-only process's
/// windows full-screen capable on its own (`_implicitlyAllowsFullScreenPrimary` bails out for
/// background-only processes), so the zoom button would stay a plain zoom button. Opting in with
/// `.fullScreenPrimary` has to happen as the window is attached, before it is first shown.
///
/// It also reports where the window's traffic lights sit vertically, so the content can line its
/// own top-right controls up with them (the titlebar is transparent and the content runs under it).
struct FullscreenWindowConfigurator: NSViewRepresentable {
    /// Distance from the top of the window to the centre of the traffic lights.
    var onControlsCenterY: (CGFloat) -> Void

    final class WindowView: NSView {
        var onControlsCenterY: (CGFloat) -> Void = { _ in }
        private var observers: [NSObjectProtocol] = []
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            apply(to: window)
            print("FullscreenWindow: fullScreenPrimary=\(window.collectionBehavior.contains(.fullScreenPrimary)), resizable=\(window.styleMask.contains(.resizable)), zoom enabled=\(window.standardWindowButton(.zoomButton)?.isEnabled ?? false), min size=\(window.minSize), max size=\(window.maxSize)")
            // SwiftUI can rewrite the window's behaviour after the first attach, so re-assert it
            // whenever the window becomes key, and re-measure the traffic lights after layout.
            // The very first click on the green button must already enter full screen, so the
            // opt-in is re-checked on every update cycle until/unless something clears it.
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self, weak window] _ in
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    self.ensureFullScreenCapable(window)
                }
            })
            // In full screen AppKit moves the toolbar into a window of its own, with an opaque backing that
            // toolbarBackgroundVisibility doesn't reach. There's no API for it, so hide that view; if AppKit
            // renames either class, the black bar simply comes back.
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { notification in
                MainActor.assumeIsolated {
                    guard let toolbarWindow = notification.object as? NSWindow,
                          toolbarWindow.className == "NSToolbarFullScreenWindow",
                          let frameView = toolbarWindow.contentView?.superview else { return }
                    Self.hideToolbarBacking(in: frameView)
                }
            })
            observers += [NSWindow.didBecomeKeyNotification, NSWindow.didResizeNotification]
                .map { name in
                    NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                        MainActor.assumeIsolated {
                            guard let self, let window else { return }
                            self.apply(to: window)
                        }
                    }
                }
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self, weak window] _ in
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    self.apply(to: window)
                    DispatchQueue.main.async { self.measureControls(in: window) }
                }
            })
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.measureControls(in: window)
            }
        }

        private static func hideToolbarBacking(in view: NSView) {
            if view.className == "NSTitlebarBackgroundView" {
                // Alpha, not isHidden: AppKit un-hides the view partway into full screen, which flashed black.
                view.alphaValue = 0
            } else {
                view.subviews.forEach(hideToolbarBacking)
            }
        }

        private func ensureFullScreenCapable(_ window: NSWindow) {
            guard !window.collectionBehavior.contains(.fullScreenPrimary) || window.collectionBehavior.contains(.fullScreenNone) else { return }
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.collectionBehavior.remove(.fullScreenNone)
        }

        private func apply(to window: NSWindow) {
            ensureFullScreenCapable(window)
            // Cleared while the view is still in this window, so it is already clear when it moves to the
            // full-screen toolbar window.
            if let frameView = window.contentView?.superview { Self.hideToolbarBacking(in: frameView) }
            window.styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            // With the toolbar (see FullscreenView), this gives the full-height titlebar, with larger,
            // vertically centred traffic lights and the larger corner radius.
            window.toolbarStyle = .unified
            measureControls(in: window)
        }

        private func measureControls(in window: NSWindow) {
            // In full screen the buttons live in a detached titlebar window, so keep the
            // windowed measurement instead.
            guard !window.styleMask.contains(.fullScreen),
                  let button = window.standardWindowButton(.closeButton),
                  let content = window.contentView else { return }
            let inWindow = button.convert(button.bounds, to: nil)
            let centerFromTop = content.frame.height - inWindow.midY
            if centerFromTop > 0 { onControlsCenterY(centerFromTop) }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeNSView(context: Context) -> WindowView {
        let view = WindowView()
        view.onControlsCenterY = onControlsCenterY
        return view
    }
    func updateNSView(_ nsView: WindowView, context: Context) {
        nsView.onControlsCenterY = onControlsCenterY
    }
}
#endif

enum MusicType {
    case spotify
    case appleMusic
}

@main
struct LyricFever: App {
    @State var viewmodel: ViewModel
    @Environment(\.openWindow) var openWindow
    @Environment(\.openURL) var openURL
    
    init() {
        // Must run before anything reads UserDefaults or opens the CoreData store
        SandboxMigration.runIfNeeded()
        _viewmodel = State(initialValue: ViewModel.shared)
    }
    
    /// `isFallback` is true when the artwork didn't come from the player (a local file's cover or MusicBrainz).
    private func fetchArtwork() async -> (image: NSImage?, isFallback: Bool) {
        if let artwork = await viewmodel.currentPlayerInstance.artworkImage {
            print("Artwork Fetch Service: Fetched from player")
            return (artwork, false)
        }
        // Spotify has no artwork URL for local files, so read the file's embedded cover art
        if let trackID = viewmodel.currentlyPlaying, trackID.count != 22,
           let trackName = viewmodel.currentlyPlayingName,
           let artistName = viewmodel.currentlyPlayingArtist,
           let artwork = await SpotifyLocalFileArtworkService.artworkImage(trackName: trackName, artistName: artistName, albumName: viewmodel.currentAlbumName) {
            print("Artwork Fetch Service: Fetched from local file's embedded artwork")
            return (artwork, true)
        }
        if let artistName = viewmodel.currentlyPlayingArtist,
           let albumName = viewmodel.currentAlbumName,
           let mbid = await MusicBrainzArtworkService.findMbid(albumName: albumName, artistName: artistName) {
            print("Artwork Fetch Service: MusicBrainz Success")
            return (await MusicBrainzArtworkService.artworkImage(for: mbid), true)
        }
        print("Artwork Fetch Service: couldn't grab mbid image nor player image")
        return (nil, false)
    }
    
    var body: some Scene {
        MenuBarExtra {
            MenubarWindowView()
                .preferredColorScheme(.dark)
                .environment(viewmodel)
        } label: {
            // Text(Image) Doesn't render propertly in MenubarExtra. Stupid Apple. Must resort to if/else
            MenubarLabelView()
                .environment(viewmodel)
            .task(id: viewmodel.currentlyPlaying) {
                if viewmodel.currentPlayer == .appleMusic {
                    print("Ignoring currentlyPlaying task because Apple Music album art workaround is active. Apple please fix AppleScript support on Apple Music pleaasee.")
                    return
                }
                if viewmodel.currentlyPlaying == nil {
                    print("Incorrect task fired. Ignored on nil currentlyPlaying value")
                    return
                }
                print("Artwork Fetch Service:Fetching new artwork image for currentlyPlaying change")
                let trackID = viewmodel.currentlyPlaying
                // A local file's artwork comes from slow lookups (its own tags, then MusicBrainz), during
                // which the previous track's cover would stay on screen. Clear it straight away.
                if let trackID, trackID.count != 22 {
                    viewmodel.artworkImage = nil
                    viewmodel.fallbackArtworkTrackID = nil
                }
                let artwork = await fetchArtwork()
                // A newer track may have started while this was loading
                guard !Task.isCancelled else {
                    return
                }
                // Assign even when nil, so the previous track's artwork never sticks around
                viewmodel.artworkImage = artwork.image
                viewmodel.fallbackArtworkTrackID = artwork.isFallback && artwork.image != nil ? trackID : nil
                // The lyrics may already have loaded (without a colour) by the time this artwork arrived
                viewmodel.applyFallbackArtworkColorIfMissing()
            }
            .task(id: viewmodel.userDefaultStorage.latestUpdateWindowShown) {
                if viewmodel.userDefaultStorage.latestUpdateWindowShown < 33 {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    openWindow(id: "update")
                    viewmodel.userDefaultStorage.latestUpdateWindowShown = 33
                }
            }
            .task(id: viewmodel.userDefaultStorage.hasOnboarded) {
                if !viewmodel.userDefaultStorage.hasOnboarded {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    openWindow(id: "onboarding")
                } else {
                    guard !viewmodel.isFirstFetch else {
                        print("Onboarding Task: ignoring false runtime call, cannot refresh as first fetch")
                        return
                    }
                    // make refreshLyrics use the same Task<> that fetch(_) uses
                    do {
                        try await viewmodel.refreshLyrics()
                    } catch {
                        print("Couldn't refresh lyrics on hasOnboarding: \(error)")
                    }
                }
            }
            .onChange(of: viewmodel.showLyrics) {
                viewmodel.toggleLyrics()
            }
            .floatingPanel(isPresented: $viewmodel.displayKaraoke) {
                KaraokeView()
                    .animation(.easeIn(duration: 0.2))
                    .environment(viewmodel)
            }
            .onAppear {
                viewmodel.onAppear(openWindow)
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name(rawValue:  "com.apple.Music.playerInfo"))) { notification in
                viewmodel.appleMusicPlaybackDidChange(notification)
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name(rawValue:  "com.spotify.client.PlaybackStateChanged"))) { notification in
                viewmodel.spotifyPlaybackDidChange(notification)
            }
            .translationTask(viewmodel.translationSessionConfig) { session in
                await viewmodel.translationTask(session)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                viewmodel.saveKaraokeFontOnTermination()
            }
            .onChange(of: viewmodel.translationSourceLanguage) {
                // don't call reloadTranslationConfigIfTranslating(), that invalidates when config is the same
                if viewmodel.userDefaultStorage.translate {
                    viewmodel.translationSessionConfig = TranslationSession.Configuration(source: viewmodel.translationSourceLanguage, target: viewmodel.userLocaleLanguage)
                }
            }
            .onChange(of: viewmodel.userLocaleLanguage) {
                let _ = viewmodel.reloadTranslationConfigIfTranslating()
            }
            .onChange(of: viewmodel.userDefaultStorage.chinesePreference) {
                viewmodel.chinesePreferenceDidChange()
            }
            .onChange(of: viewmodel.userDefaultStorage.romanize) {
                viewmodel.romanizeDidChange()
            }
//            .onChange(of: viewmodel.userDefaultStorage.romanizeMetadata) {
//                if viewmodel.userDefaultStorage.romanizeMetadata {
//                    viewmodel.romanizeMetadata()
//                }
//            }
            .onChange(of: viewmodel.userDefaultStorage.translate) {
                if !viewmodel.reloadTranslationConfigIfTranslating() {
                    viewmodel.translatedLyric = []
                }
            }
            .onChange(of: viewmodel.currentPlayer) {
                print("Setting hasOnboarded to false due to player change")
                viewmodel.userDefaultStorage.hasOnboarded = false
            }
            .onChange(of: viewmodel.fullscreen) {
                if viewmodel.fullscreen {
                    openWindow(id: "fullscreen")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
            }
            .onChange(of: viewmodel.userDefaultStorage.hasOnboarded) {
                if viewmodel.userDefaultStorage.hasOnboarded {
                    viewmodel.didOnboard()
                } else {
                    viewmodel.stopLyricUpdater()
                }
            }
            .onChange(of: viewmodel.userDefaultStorage.translate) {
                viewmodel.openTranslationHelpOnFirstRun(openURL)
            }
            .onChange(of: viewmodel.userDefaultStorage.cookie) {
                viewmodel.spotifyLyricProvider.accessToken = nil
            }
            .onChange(of: viewmodel.isPlaying) {
                if viewmodel.isPlaying, viewmodel.showLyrics, viewmodel.userDefaultStorage.hasOnboarded {
                    if !viewmodel.currentlyPlayingLyrics.isEmpty  {
                        print("timer started for spotify change, lyrics not nil")
                        viewmodel.startLyricUpdater()
                    }
                } else {
                    viewmodel.stopLyricUpdater()
                }
            }
            .task(id: viewmodel.currentlyPlayingAppleMusicPersistentID) {
                if viewmodel.currentlyPlayingAppleMusicPersistentID != nil {
                    print("Apple Music: calling Starter on new persistent ID")
                    await viewmodel.appleMusicStarter()
                }
            }
            .onChange(of: viewmodel.currentlyPlaying) {
                print("song change")
                Task {
                    await viewmodel.onCurrentlyPlayingIDChange()
                }
            }
        }
        .menuBarExtraStyle(.window)
        Window("Lyric Fever: Fullscreen", id: "fullscreen") {
            FullscreenView()
                .windowFullScreenBehavior(.enabled)
                .background(FullscreenWindowConfigurator { viewmodel.windowControlsCenterY = $0 })
                .frame(minWidth: 640, minHeight: 440)
                .preferredColorScheme(.dark)
                .environment(viewmodel)
                .onAppear {
                    viewmodel.userDefaultStorage.fullscreenWasOpen = true
                    Task { @MainActor in
                        // Opens as a regular window; the green button (or ⌃⌘F) makes it full screen.
                        let window = NSApp.windows.first {$0.identifier?.rawValue == "fullscreen"}
                        viewmodel.fullscreenOnActiveSpace = window?.occlusionState.contains(.visible) ?? false
                        // Focused = the fullscreen window, or one of its own popovers/sheets, is the key window.
                        // In true full screen it covers the whole Space, so focus doesn't matter there.
                        let isFocused: () -> Bool = {
                            guard let window else { return false }
                            if window.styleMask.contains(.fullScreen) { return true }
                            guard let key = NSApp.keyWindow else { return false }
                            return key === window || key.parent === window || key.sheetParent === window
                        }
                        viewmodel.fullscreenIsFocused = isFocused()
                        for token in viewmodel.fullscreenObserverTokens {
                            NotificationCenter.default.removeObserver(token)
                        }
                        viewmodel.fullscreenObserverTokens = [
                            // Any window changing key status: re-read once the hand-over (e.g. window to its
                            // popover) has finished, so it doesn't read as a gap in between.
                            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
                                Task { @MainActor in viewmodel.fullscreenIsFocused = isFocused() }
                            },
                            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in
                                Task { @MainActor in viewmodel.fullscreenIsFocused = isFocused() }
                            },
                            NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { _ in
                                Task { @MainActor in viewmodel.fullscreenIsFocused = isFocused() }
                            },
                            NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { _ in
                                Task { @MainActor in viewmodel.fullscreenIsFocused = isFocused() }
                            },
                            // occlusionState is the compositor's own live visibility signal, so it tracks a
                            // Space-switch gesture as it actually lands instead of racing isOnActiveSpace,
                            // which briefly read stale when checked from activeSpaceDidChangeNotification.
                            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { _ in
                                Task { @MainActor in
                                    viewmodel.fullscreenOnActiveSpace = window?.occlusionState.contains(.visible) ?? false
                                }
                            }
                        ]
                    }
                }
                .onDisappear {
                    // Closed by the user, not by the app quitting (which should leave it to reopen).
                    if !viewmodel.isTerminating {
                        viewmodel.userDefaultStorage.fullscreenWasOpen = false
                    }
                    NSApp.setActivationPolicy(.accessory)
                    viewmodel.fullscreen = false
                    viewmodel.fullscreenOnActiveSpace = false
                    viewmodel.fullscreenIsFocused = false
                    for token in viewmodel.fullscreenObserverTokens {
                        NotificationCenter.default.removeObserver(token)
                    }
                    viewmodel.fullscreenObserverTokens = []
                }
        }
        .defaultSize(width: min(1280, NSScreen.mainWidth), height: min(820, NSScreen.mainHeight))
        .commands { FullscreenCommands() }
        .windowResizability(.contentMinSize)
        Window("Lyric Fever: Onboarding", id: "onboarding") { // << here !!
            OnboardingWindow().frame(minWidth: 700, maxWidth: 700, minHeight: 600, maxHeight: 600, alignment: .center)
                .environment(viewmodel)
                .preferredColorScheme(.dark)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                }
                .onDisappear {
                    if !viewmodel.fullscreen {
                        NSApp.setActivationPolicy(.accessory)
                    }
                }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .windowLevel(.floating)
        Window("Lyric Fever: Searching for \(viewmodel.currentlyPlayingName ?? "-") by \(viewmodel.currentlyPlayingArtist ?? "-")", id: "search") {
            SearchWindow().frame(minWidth: 700, maxWidth: 700, minHeight: 500, maxHeight: 500, alignment: .center)
                .environment(viewmodel)
                .preferredColorScheme(.dark)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                }
                .onDisappear {
                    if !viewmodel.fullscreen {
                        NSApp.setActivationPolicy(.accessory)
                    }
                }
        }
        .windowResizability(.contentSize)
        Window("Lyric Fever: Update 2.3", id: "update") { // << here !!
            UpdateWindow().frame(minWidth: 700, maxWidth: 700, alignment: .center)
                .environment(viewmodel)
                .preferredColorScheme(.dark)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                }
                .onDisappear {
                    if !viewmodel.fullscreen {
                        NSApp.setActivationPolicy(.accessory)
                    }
                }
        }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
            .windowLevel(.floating)
    }
}


extension String {
  // https://gist.github.com/budidino/8585eecd55fd4284afaaef762450f98e
    @MainActor
    func trunc(length: Int? = nil, trailing: String = "…") -> String {
        let length = length ?? ViewModel.shared.userDefaultStorage.truncationLength
        return (self.count > length) ? self.prefix(length) + trailing : self
    }

    /// Whether two lines differ only in capitalization, punctuation and whitespace, so a "translation" isn't shown twice
    func isSameLyric(as other: String) -> Bool {
        let ignored = CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)
        func stripped(_ text: String) -> String {
            String(String.UnicodeScalarView(text.unicodeScalars.filter { !ignored.contains($0) }))
        }
        return stripped(self).caseInsensitiveCompare(stripped(other)) == .orderedSame
    }
}

