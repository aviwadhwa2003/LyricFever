//
//  viewModel.swift
//  SpotifyLyricsInMenubar
//
//  Created by Avi Wadhwa on 14/08/23.
//

import Foundation
#if os(macOS)
#endif
import CoreData
import AmplitudeSwift
import SwiftUI
import MediaPlayer
#if os(macOS)
import WebKit
import Translation
import KeyboardShortcuts
import MediaRemoteAdapter
#endif

@MainActor
@Observable class ViewModel {
    static let shared = ViewModel()
    
    // Apple Music Tahoe broken AppleScript workaround
    let musicController = MediaController(bundleIdentifiers: ["com.apple.Music"])
    // Spotify posts no PlaybackStateChanged on a seek or same-song restart; MediaRemote reports both
    let spotifyMediaController = MediaController(bundleIdentifiers: ["com.spotify.client"])

    // SwiftUI can coalesce A → stopped → A within one render pass.
    private(set) var trackRevision = 0
    var currentlyPlaying: String? {
        didSet {
            guard oldValue != currentlyPlaying else { return }
            trackRevision &+= 1
            requestedTrackID = nil
            artworkImage = nil
            networkFetchErrors = []
            cancelLyricFetch()
            clearDisplayedLyrics()
        }
    }
    
    var currentVolume: Int = 0
    var isStopped = false
    
    var artworkImage: NSImage? {
        didSet {
            #if os(macOS)
            // The background colour follows whichever cover is on screen
            currentBackground = artworkImage?.findSpotifyLikeBackgroundColor().map { Color(nsColor: $0) }
            #endif
        }
    }
    var currentArtworkURL: URL?

    var duration: Int = 0
    var currentTime = CurrentTimeWithStoredDate(currentTime: 0)
    
    private func initAppleMusicWorkaround() {
        musicController.onTrackInfoReceived = { [weak self] data, info in
            let requestedID = info?["trackID"] as? String
            Task { @MainActor in
                guard let self, let data, self.currentPlayer == .appleMusic,
                      self.userDefaultStorage.hasOnboarded,
                      self.matchesMusicTrack(title: data.title, artist: data.artist,
                                             album: data.album, requestedID: requestedID) else { return }
                // Music may send seek events without a playerInfo notification (#210).
                self.resyncToPlayerPosition()
                // A position-only event must not drop this track's cover.
                if let artwork = data.artwork { self.artworkImage = artwork }
            }
        }
        musicController.startListening()
    }

    func matchesMusicTrack(title: String?, artist: String?, album: String?, requestedID: String?) -> Bool {
        guard let id = currentlyPlaying, let title, title == currentlyPlayingName,
              requestedID == nil || requestedID == id else { return false }
        if let artist, !artist.isEmpty, let expected = currentlyPlayingArtist, artist != expected { return false }
        if let album, !album.isEmpty, let expected = currentAlbumName, album != expected { return false }
        return true
    }

    private func initSpotifySeekListener() {
        spotifyMediaController.onTrackInfoReceived = { [weak self] data, _ in
            let title = data?.title
            Task { @MainActor in
                // A different title is a track change, which PlaybackStateChanged handles
                guard let self, self.currentPlayer == .spotify, title != nil, title == self.currentlyPlayingName else {
                    return
                }
                self.resyncToPlayerPosition()
            }
        }
        spotifyMediaController.startListening()
    }
    
    // A seek must never trigger Spotify's play() drift workaround (#264).
    func resyncToPlayerPosition() {
        guard currentlyPlaying != nil, userDefaultStorage.hasOnboarded,
              let position = currentPlayerInstance.currentTime, position.isFinite else { return }
        currentTime = CurrentTimeWithStoredDate(currentTime: position)
        scheduleLyrics(at: position)
    }

    // The lyric updater only reassigns `currentTime` when it actually checks (e.g. advancing
    // to the next lyric line), not every second, so between checks this extrapolates forward
    // from that last known (value, captured-at-date) pair using wall-clock time elapsed since.
    // Only valid while actually playing: paused, there's no further progress to extrapolate, so
    // this returns the frozen stored value as-is rather than drifting it forward.
    func currentTimeValue(for date: Date) -> TimeInterval {
        guard currentlyPlaying != nil else { return 0 }
        let value = isPlaying ? currentTime.adjustedCurrentTime(for: date) : currentTime.currentTime
        guard value.isFinite else { return 0 }
        return min(Double(duration > 0 ? duration : Int(Int32.max)), max(0, value))
    }

    func formattedCurrentTime(for date: Date) -> String {
        let totalSeconds = Int(currentTimeValue(for: date) / 1000)
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = [.pad]
        return formatter.string(from: TimeInterval(totalSeconds)) ?? "0:00"
    }
    
    var formattedDuration: String {
        let totalSeconds = duration / 1000
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = [.pad]
        return formatter.string(from: TimeInterval(totalSeconds)) ?? "0:00"
    }
    
    #if os(macOS)
    var updaterService = UpdaterService()
    var appleMusicPlayer = AppleMusicPlayer()
    var spotifyPlayer = SpotifyPlayer()
    #else
    var currentTab = TabType.nowPlaying
    var spotifyPlayer = TVSpotifyPlayer()
    var hasWebApiOnboarded = false
    #endif
    
    var currentPlayerInstance: Player {
        #if os(macOS)
        switch currentPlayer {
            case .appleMusic:
                return appleMusicPlayer
            case .spotify:
                return spotifyPlayer
        }
        #else
        return spotifyPlayer
        #endif
    }
    
    // Spotify toggles playback via a ScriptingBridge call, a blocking round trip to the other app.
    // The real `isPlaying` only updates once Spotify posts its own "player state changed"
    // notification back to us, which made the pause button visibly lag behind the click. Flip the
    // flag optimistically here so the icon updates instantly; the real notification
    // (spotifyPlaybackDidChange) corrects it moments later if the toggle didn't go through.
    func togglePlayback() {
        if currentPlayer == .spotify {
            isPlaying.toggle()
        }
        currentPlayerInstance.togglePlayback()
    }

    #if os(macOS)
    var translationSessionConfig: TranslationSession.Configuration?
    #endif
    var userDefaultStorage = UserDefaultStorage()
    
    #if os(macOS)
    // Karaoke Font
    var karaokeFont: NSFont
    
    // nil to deal with previously saved songs that don't have lang saved with them
    // or for LRCLIB
    var currentBackground: Color? = nil
    
    var animatedDisplay: Bool {
        get {
            displayKaraoke || fullscreen
        }
        set {
            
        }
    }
    
    var canDisplayLyrics: Bool {
        showLyrics && !lyricsIsEmptyPostLoad
    }

    var displayKaraoke: Bool {
        get {
            let hiddenByFullscreen = fullscreen && fullscreenOnActiveSpace && karaokeScreen != nil && karaokeScreen == fullscreenScreen
            return showLyrics && isPlaying && userDefaultStorage.karaoke && !karaokeModeHovering && (currentlyPlayingLyricsIndex != nil) && !hiddenByFullscreen
        }
        set {
            
        }
    }
    // Which screen the karaoke panel and fullscreen window currently sit on, kept in sync by
    // FloatingPanel and the fullscreen Window's NSWindow.didChangeScreenNotification observers,
    // so displayKaraoke can hide karaoke mode only when both share a monitor. fullscreenOnActiveSpace
    // also has to be tracked separately: a fullscreen window keeps its NSScreen even when the user
    // swipes to a different (non-fullscreen) Space on that same monitor, so screen equality alone
    // would keep karaoke hidden after swiping away from the fullscreen Space.
    var karaokeScreen: NSScreen?
    var fullscreenScreen: NSScreen?
    var fullscreenOnActiveSpace: Bool = false
    @ObservationIgnored var fullscreenObserverTokens: [NSObjectProtocol] = []
    var displayFullscreen: Bool {
        get {
            fullscreen
        }
        set {
            if fullscreen {
                NSApp.windows.first {$0.identifier?.rawValue == "fullscreen"}?.makeKeyAndOrderFront(self)
                NSApplication.shared.activate(ignoringOtherApps: true)
            } else {
                fullscreen = true
                NSApp.setActivationPolicy(.regular)
            }
        }
    }
    #endif
    
    var currentlyPlayingName: String?
    var currentlyPlayingArtist: String?
    var currentAlbumName: String?
    var currentlyPlayingLyrics: [LyricLine] = []
    var currentlyPlayingLyricsIndex: Int?
    var isPlaying: Bool = false {
        didSet {
            // currentTime is only re-anchored by the lyric updater (once per lyric line), so
            // pausing/resuming needs to re-anchor it here: on pause, freeze at the extrapolated
            // position instead of snapping back to the last line's anchor; on resume, restart the
            // wall-clock from now so the paused duration isn't extrapolated as playback.
            if oldValue && !isPlaying {
                currentTime = CurrentTimeWithStoredDate(currentTime: currentTime.adjustedCurrentTime(for: Date()))
            } else if !oldValue && isPlaying {
                currentTime = CurrentTimeWithStoredDate(currentTime: currentTime.currentTime)
            }
        }
    }
    var romanizedLyrics: [String] = []
    var chineseConversionLyrics: [String] = []
    var translatedLyric: [String] = []
    var showLyrics = true
    #if os(macOS)
    var fullscreen = false
    var spotifyConnectDelay = false { didSet { resyncToPlayerPosition() } }
    var airplayDelay = false { didSet { resyncToPlayerPosition() } }

    private var globalOffset = UserDefaults.standard.integer(forKey: "globalLyricOffset")
    private var songOffsets = UserDefaults.standard.dictionary(forKey: "songLyricOffsets") as? [String: Int] ?? [:]

    func lyricOffset(forSong: Bool) -> Int {
        let value = forSong ? (currentlyPlaying.flatMap { songOffsets[$0] } ?? 0) : globalOffset
        return min(5000, max(-5000, value))
    }

    func adjustLyricOffset(by delta: Int?, forSong: Bool, revision: Int) {
        guard !forSong || (revision == trackRevision && canEditTrack) else { return }
        setLyricOffset(delta.map { lyricOffset(forSong: forSong) + $0 } ?? 0, forSong: forSong)
    }

    func setLyricOffset(_ value: Int, forSong: Bool) {
        let offset = min(5000, max(-5000, value)) / 100 * 100
        if forSong {
            guard let id = currentlyPlaying else { return }
            songOffsets[id] = offset == 0 ? nil : offset
            UserDefaults.standard.set(songOffsets, forKey: "songLyricOffsets")
        } else {
            globalOffset = offset
            UserDefaults.standard.set(offset, forKey: "globalLyricOffset")
        }
        resyncToPlayerPosition()
    }

    // Positive offsets show lyrics earlier. Keep the playback clock unmodified.
    var lyricTimingAdjustment: Double {
        let connect = currentPlayer == .spotify && spotifyConnectDelay ? userDefaultStorage.spotifyConnectDelayCount : 0
        let compensation = (animatedDisplay ? 400 : 0) - (airplayDelay ? 2000 : 0)
        return Double(lyricOffset(forSong: true) + lyricOffset(forSong: false) + compensation) + Double(connect)
    }
    #endif
    var isFetchingTranslation = false
    // Counts translation runs, so that one a newer run has replaced leaves everything alone
    @ObservationIgnored private var translationRun = 0
    var translationExists: Bool { !translatedLyric.isEmpty}
    
    // CoreData container (for saved lyrics)
    let coreDataContainer: NSPersistentContainer
    
    // Logging / Analytics
    let amplitude = Amplitude(configuration: .init(apiKey: amplitudeKey))
    
    var isHearted = false
    
    // Async Tasks (Lyrics fetch, Lyrics Updater)
    private var currentFetchTask: Task<[LyricLine], Error>?
    private var currentLyricsUpdaterTask: Task<Void,Error>?
    private var currentLyricsDriftFix: Task<Void,Error>?
    var isFetching = false
    
    // Songs are translated to user locale
    let systemLocale: Locale
    let systemLocaleString: String
    var translationSourceLanguage: Locale.Language?
//    var translationTargetLanguage: Locale.Language?
    var userLocaleLanguage: Locale.Language {
        if let translationTargetLanguage = userDefaultStorage.translationTargetLanguage {
            return translationTargetLanguage
        } else {
            return systemLocale.language
        }
    }
    var userLocaleLanguageString: String {
        if let translationTargetLanguage = userDefaultStorage.translationTargetLanguage, let translationTargetLanguageString = Locale.current.localizedString(forIdentifier: translationTargetLanguage.minimalIdentifier) {
            return translationTargetLanguageString
        } else {
            return systemLocaleString
        }
    }

    // Override menubar with an update message
    var mustUpdateUrgent: Bool = false

    // Delayed variable to hook onto for fullscreen (whether to display lyrics or not)
    // Prevents flickering that occurs when we directly bind to currentlyPlayingLyrics.isEmpty()
    var lyricsIsEmptyPostLoad: Bool = true

    // Errors thrown by individual providers during the most recent automatic lyric fetch
    // (not "no lyrics found", which isn't an error, just an empty, successful result).
    // Surfaced in the menubar window so failures aren't only visible in the console.
    var networkFetchErrors: [String] = []
    
    #if os(macOS)
    // UI element used to hide if karaokeModeHoveringSetting is true
    var karaokeModeHovering: Bool = false
    
    #endif
    
    #if os(macOS)
    var currentPlayer: PlayerType {
        get {
            if self.userDefaultStorage.spotifyOrAppleMusic {
                return .appleMusic
            } else {
                return .spotify
            }
        } set {
            if newValue == .appleMusic {
                self.userDefaultStorage.spotifyOrAppleMusic = true
            } else {
                self.userDefaultStorage.spotifyOrAppleMusic = false
            }
        }
    }
    #else
    @ObservationIgnored var currentPlayer: Player {
        return spotifyPlayer
    }
    #endif
    
    var currentDuration: Int? {
        currentPlayerInstance.duration
    }
    var isPlayerRunning: Bool {
        currentPlayerInstance.isRunning
    }
    
    var spotifyLyricProvider = SpotifyLyricProvider()
    var lRCLyricProvider = LRCLIBLyricProvider()
    var netEaseLyricProvider = NetEaseLyricProvider()
    var kugouLyricProvider = KugouLyricProvider()
    var qqMusicLyricProvider = QQMusicLyricProvider()
    var spicyLyricsProvider = SpicyLyricsProvider()
    var petitLyricsProvider = PetitLyricsProvider()
    #if os(macOS)
    var localFileUploadProvider = LocalFileUploadProvider()
    #endif
    @ObservationIgnored lazy var allNetworkLyricProviders: [LyricProvider] = [spotifyLyricProvider, spicyLyricsProvider, lRCLyricProvider, netEaseLyricProvider, kugouLyricProvider, qqMusicLyricProvider, petitLyricsProvider]
    
    // custom order because LRCLIB is tweaking for the time being
    @ObservationIgnored lazy var allNetworkLyricProvidersForSearch: [LyricProvider] = [spotifyLyricProvider, spicyLyricsProvider, netEaseLyricProvider, lRCLyricProvider, kugouLyricProvider, qqMusicLyricProvider, petitLyricsProvider]
    
    @ObservationIgnored private var requestedTrackID: String?
    
    init() {
        // Set our user locale for translation language
        systemLocale = Locale.preferredLocale()
        systemLocaleString = Locale.preferredLocaleString() ?? ""
        
        #if os(macOS)
        // Generate user-saved font and load it
        let karaokeFontSize: Double = UserDefaults.standard.double(forKey: "karaokeFontSize")
        let karaokeFontName: String? = UserDefaults.standard.string(forKey: "karaokeFontName")
        if let karaokeFontName, karaokeFontSize != 0, let ourKaraokeFont = NSFont(name: karaokeFontName, size: karaokeFontSize) {
            karaokeFont = ourKaraokeFont
        } else {
            karaokeFont = NSFont.systemFont(ofSize: 30, weight: .light)
        }
        #endif
        
        
        // Load our CoreData container for Lyrics
        coreDataContainer = NSPersistentContainer(name: "Lyrics")
        
        initAppleMusicWorkaround()
        initSpotifySeekListener()
        
        coreDataContainer.loadPersistentStores { description, error in
            if let error = error {
                fatalError("Error: \(error.localizedDescription)")
            }
            self.coreDataContainer.viewContext.mergePolicy = NSMergePolicy.overwrite
        }
        #if os(macOS)
        // Check if user must urgently update (overrides menubar)
        Task {
            mustUpdateUrgent = await updaterService.urgentUpdateExists
        }

        // Registered before the early returns below, so they work even when the app launches before
        // the player or before onboarding. Like the menubar buttons, they do nothing until onboarded.
        KeyboardShortcuts.onKeyUp(for: .init("karaoke")) { [self] in
            guard userDefaultStorage.hasOnboarded else { return }
            userDefaultStorage.karaoke.toggle()
        }
        KeyboardShortcuts.onKeyUp(for: .init("lyrics")) { [self] in
            guard userDefaultStorage.hasOnboarded else { return }
            showLyrics.toggle()
        }
        KeyboardShortcuts.onKeyUp(for: .init("translate")) { [self] in
            guard userDefaultStorage.hasOnboarded else { return }
            userDefaultStorage.translate.toggle()
        }
        KeyboardShortcuts.onKeyUp(for: .init("romanize")) { [self] in
            guard userDefaultStorage.hasOnboarded else { return }
            userDefaultStorage.romanize.toggle()
        }
        KeyboardShortcuts.onKeyUp(for: .init("fullscreen")) { [self] in
            guard userDefaultStorage.hasOnboarded else { return }
            displayFullscreen.toggle()
        }

        // onAppear()
        print("on appear running")
        if userDefaultStorage.latestUpdateWindowShown < 23 {
            return
        }
        #endif
        if currentPlayer == .spotify && userDefaultStorage.cookie.isEmpty {
            print("Setting hasOnboarded to false due to empty cookie")
            userDefaultStorage.hasOnboarded = false
            return
        }
        guard userDefaultStorage.hasOnboarded else {
            return
        }
        guard isPlayerRunning else {
            return
        }
        print("Application just started. lets check whats playing")
        
        isPlaying = currentPlayerInstance.isPlaying
        userDefaultStorage.hasOnboarded = currentPlayerInstance.isAuthorized
        guard userDefaultStorage.hasOnboarded else {
            return
        }
        
    }
    
    @MainActor
    func fetchAllNetworkLyrics() async -> NetworkFetchReturn {
        networkFetchErrors = []
        guard let currentlyPlaying, let currentlyPlayingName else {
            return NetworkFetchReturn(lyrics: [])
        }
        let durationMS = duration
        for networkLyricProvider in allNetworkLyricProviders {
            if networkLyricProvider is SpotifyLyricProvider && userDefaultStorage.cookie.isEmpty { continue }
            // The fetch can be cancelled mid-search (e.g. the song or album was just marked instrumental)
            if Task.isCancelled || self.currentlyPlaying != currentlyPlaying {
                print("FetchAllNetworkLyrics: cancelled, stopping before \(networkLyricProvider.providerName)")
                return NetworkFetchReturn(lyrics: [])
            }
            do {
                print("FetchAllNetworkLyrics: fetching from \(networkLyricProvider.providerName)")
                let response = try await networkLyricProvider.fetchNetworkLyrics(trackName: currentlyPlayingName, trackID: currentlyPlaying, currentlyPlayingArtist: currentlyPlayingArtist, currentAlbumName: currentAlbumName, durationMS: durationMS)
                // Don't save lyrics for a search that was cancelled while the provider was answering
                if Task.isCancelled || self.currentlyPlaying != currentlyPlaying {
                    print("FetchAllNetworkLyrics: cancelled, discarding the result from \(networkLyricProvider.providerName)")
                    return NetworkFetchReturn(lyrics: [])
                }
                let lyrics = response.cleaned()
                if !lyrics.lyrics.isEmpty {
                    amplitude.track(eventType: "\(networkLyricProvider.providerName) Fetch")
                    print("FetchAllNetworkLyrics: returning lyrics from \(networkLyricProvider.providerName)")
                    return lyrics
                } else {
                    print("FetchAllNetworkLyrics: no lyrics from \(networkLyricProvider.providerName)")
                }
            } catch SpotifyLyricError.isLocalFile {
                // Local files (added from the user's own disk, not Spotify's catalog) can
                // never have Spotify-hosted lyrics. That's expected, not an error, so
                // it doesn't go in networkFetchErrors.
                print("FetchAllNetworkLyrics: \(networkLyricProvider.providerName) skipped for a local file")
            } catch {
                // A cancelled request throws too; that's not a provider failure worth listing
                if Task.isCancelled || self.currentlyPlaying != currentlyPlaying {
                    return NetworkFetchReturn(lyrics: [])
                }
                print("Caught exception on \(networkLyricProvider.providerName): \(error)")
                networkFetchErrors.append("\(networkLyricProvider.providerName): \(error.localizedDescription)")
            }
        }
        return NetworkFetchReturn(lyrics: [])
    }
    
    #if os(macOS)
    func refreshLyrics() async throws {
        // A refresh bypasses old Spotify matches, but keeps the current lines and
        // saved mapping intact until there is a usable answer (upstream #218).
        guard canEditTrack, let id = currentlyPlaying, let title = currentlyPlayingName,
              let lines = await fetch(for: id, title, checkCoreDataFirst: false),
              currentlyPlaying == id, !lines.isEmpty else { return }
        setNewLyricsColorTranslationRomanizationAndStartUpdater(with: lines)
    }

    // Runs once user has completed Spotify log-in. Attempt to extract cookie
    func checkIfLoggedIn() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            if let temporaryCookie = cookies.first(where: {$0.name == "sp_dc"}) {
                print("found the sp_dc cookie")
                self.userDefaultStorage.cookie = temporaryCookie.value
                NotificationCenter.default.post(name: Notification.Name("didLogIn"), object: nil)
            }
        }
    }
    
    func openSettings(_ openWindow: OpenWindowAction) {
        openWindow(id: "onboarding")
        NSApplication.shared.activate(ignoringOtherApps: true)
//        // send notification to check auth
//        NotificationCenter.default.post(name: Notification.Name("didClickSettings"), object: nil)
    }
    #endif
    
    func toggleLyrics() {
        if showLyrics {
            startLyricUpdater()
        } else {
            stopLyricUpdater()
        }
    }
    
    func openTranslationHelpOnFirstRun(_ openURL: OpenURLAction) {
        if !userDefaultStorage.hasTranslated {
            openURL(URL(string: "https://aviwadhwa.com/TranslationHelp")!)
        }
        userDefaultStorage.hasTranslated = true
    }
    
    @MainActor
    func translationTask(_ session: TranslationSession) async {
        translationRun += 1
        let run = translationRun
        isFetchingTranslation = true
        let lyrics = currentlyPlayingLyrics
        let translationResponse = await TranslationService.translationTask(session, request: lyrics.map { TranslationSession.Request(lyric: $0) })

        // A newer run has taken over: the status, translation and config are now its to set
        guard run == translationRun else { return }
        // Drop the result if the lyrics were replaced while it was being translated
        guard currentlyPlayingLyrics == lyrics else {
            isFetchingTranslation = false
            return
        }

        switch translationResponse {
            case .success(let array):
                print("Translation Service: isFetchingTranslation set to false due to success")
                isFetchingTranslation = false
                if lyrics.count == array.count {
                    translatedLyric = array.map {
                        $0.targetText
                    }
                }
            case .needsConfigUpdate(let language):
                // TODO: why do i sleep?
//                try? await Task.sleep(for: .seconds(1))
                translationSessionConfig = TranslationSession.Configuration(source: language, target: userLocaleLanguage)
            case .failure:
                print("Translation Service: isFetchingTranslation set to false due to failure")
                isFetchingTranslation = false
                return
        }
    }
    
    func romanizeDidChange() {
        if userDefaultStorage.romanize {
            // Generate romanized lyrics from chinese conversion
            if !chineseConversionLyrics.isEmpty {
                print("Romanized Lyrics generated from romanize value change for song \(String(describing: currentlyPlaying)) with chinese conversion")
                romanizedLyrics = chineseConversionLyrics.compactMap({
                    RomanizerService.generateRomanizedLyric(LyricLine(startTime: 0, words: $0))
                })
            // Generate romanized lyrics from original lyrics
            } else {
                print("Romanized Lyrics generated from romanize value change for song \(String(describing: currentlyPlaying))")
                romanizedLyrics = currentlyPlayingLyrics.compactMap({
                    RomanizerService.generateRomanizedLyric($0)
                })
            }
            
//            romanizeMetadata()
        } else {
            romanizedLyrics = []
        }
    }
    
    // Only called when Romanize is true
//    func romanizeMetadata() {
//        // Generate romanized metadata from name & artist
//        if userDefaultStorage.romanizeMetadata, let currentlyPlayingName, let romanizedName = RomanizerService.generateRomanizedString(currentlyPlayingName), let currentlyPlayingArtist, let romanizedArtist = RomanizerService.generateRomanizedString(currentlyPlayingArtist) {
//            self.currentlyPlayingName = romanizedName
//            self.currentlyPlayingArtist = romanizedArtist
//        }
//    }
    
    func romanizeName(_ currentlyPlayingName: String) -> String? {
        if let romanizedName = RomanizerService.generateRomanizedString(currentlyPlayingName) {
            return romanizedName
        }
        return nil
    }
    
    func romanizeArtist(_ currentlyPlayingArtist: String) -> String? {
        if let romanizedArtist = RomanizerService.generateRomanizedString(currentlyPlayingArtist) {
            return romanizedArtist
        }
        return nil
    }
    
    func chinesePreferenceDidChange() {
        if let chinesePreference = ChineseConversion(rawValue: userDefaultStorage.chinesePreference), chinesePreference != .none {
            print("Generating Chinese conversion for song \(String(describing: currentlyPlaying)) to chinese style \(chinesePreference.description)")
            //TODO: check if Task was cancelled
            let chineseConversionLyrics = RomanizerService.generateChineseConversion(currentlyPlayingLyrics, to: chinesePreference)
            //TODO: check if Task was cancelled
            if !Task.isCancelled {
                self.chineseConversionLyrics = chineseConversionLyrics
            }
        } else {
            chineseConversionLyrics = []
        }
    }
    
    #if os(macOS)
    func saveKaraokeFontOnTermination() {
        // This code will be executed just before the app terminates
     UserDefaults.standard.set(karaokeFont.fontName, forKey: "karaokeFontName")
     UserDefaults.standard.set(Double(karaokeFont.pointSize), forKey: "karaokeFontSize")
    }
    
    // Playback-state notifications fire on pause/resume/seek/track change, which are exactly the
    // moments the extrapolated currentTime can be wrong (the lyric updater only re-anchors it once
    // per lyric line), so take a fresh reading from the player itself.
    private func reanchorCurrentTimeFromPlayer() {
        guard let livePosition = currentPlayerInstance.currentTime, livePosition.isFinite else { return }
        currentTime = CurrentTimeWithStoredDate(currentTime: livePosition)
    }

    var canEditTrack: Bool {
        userDefaultStorage.hasOnboarded && currentlyPlaying?.isEmpty == false &&
        currentlyPlayingName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private func clearTrack() {
        isPlaying = false
        isStopped = true
        currentlyPlaying = nil
        currentlyPlayingName = nil
        currentlyPlayingArtist = nil
        currentAlbumName = nil
        duration = 0
        currentTime = CurrentTimeWithStoredDate(currentTime: 0)
        artworkImage = nil
    }

    private func setMusicTrack(name: String?, artist: String?, album: String?) {
        guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clearTrack()
            return
        }
        isStopped = false
        currentlyPlayingName = name
        currentlyPlayingArtist = artist
        currentAlbumName = album
        duration = appleMusicPlayer.duration ?? 0
        let previousID = currentlyPlaying
        currentlyPlaying = appleMusicSongID(artist: artist, name: name, album: album)
        if previousID != currentlyPlaying {
            currentTime = CurrentTimeWithStoredDate(currentTime: 0)
        }
        // The first media packet may arrive before the track notification.
        if userDefaultStorage.hasOnboarded, let id = currentlyPlaying, artworkImage == nil {
            musicController.updatePlayerState(userInfo: ["trackID": id])
        }
        reanchorCurrentTimeFromPlayer()
        if previousID == currentlyPlaying {
            scheduleLyrics(at: currentTime.currentTime)
        }
    }

    func appleMusicPlaybackDidChange(_ notification: Notification) {
        guard currentPlayer == .appleMusic else { return }
        let state = notification.userInfo?["Player State"] as? String
        guard state != "Stopped" else {
            clearTrack()
            return
        }
        isPlaying = state == "Playing"
        setMusicTrack(name: notification.userInfo?["Name"] as? String,
                      artist: notification.userInfo?["Artist"] as? String,
                      album: notification.userInfo?["Album"] as? String)
    }

    func spotifyPlaybackDidChange(_ notification: Notification) {
        guard currentPlayer == .spotify else {
            return
        }
        if notification.userInfo?["Player State"] as? String == "Stopped" {
            clearTrack()
            return
        }
        isStopped = false
        if notification.userInfo?["Player State"] as? String == "Playing" {
            print("is playing")
            isPlaying = true
        } else {
            print("paused. timer canceled")
            isPlaying = false
            // manually cancels the lyric-updater task bc media is paused
        }
        reanchorCurrentTimeFromPlayer()
        guard let id = (notification.userInfo?["Track ID"] as? String)?.spotifyProcessedUrl(), !id.isEmpty,
              let title = notification.userInfo?["Name"] as? String, !title.isEmpty else {
            clearTrack()
            return
        }
        currentlyPlayingName = title
        currentlyPlayingArtist = spotifyPlayer.artistName
        currentAlbumName = spotifyPlayer.albumName
        duration = currentPlayerInstance.duration ?? 0
        currentlyPlaying = id
    }

    func onCurrentlyPlayingIDChange() async {
        guard userDefaultStorage.hasOnboarded, let id = currentlyPlaying,
              let title = currentlyPlayingName, requestedTrackID != id else { return }
        requestedTrackID = id
        if let lyrics = await fetch(for: id, title), currentlyPlaying == id, userDefaultStorage.hasOnboarded {
            setNewLyricsColorTranslationRomanizationAndStartUpdater(with: lyrics)
        }
    }

    func suspendLyrics() {
        requestedTrackID = nil
        cancelLyricFetch()
        clearDisplayedLyrics()
    }

    private func setCurrentProperties() {
        switch currentPlayer {
            case .appleMusic:
                setMusicTrack(name: appleMusicPlayer.trackName, artist: appleMusicPlayer.artistName, album: appleMusicPlayer.albumName)
            case .spotify:
                if let currentTrack = spotifyPlayer.trackID, let currentTrackName = spotifyPlayer.trackName, let currentArtistName =  spotifyPlayer.artistName, currentTrack != "", currentTrackName != "", let duration = spotifyPlayer.duration, let currentAlbumName = spotifyPlayer.albumName {
                    currentlyPlaying = currentTrack
                    currentlyPlayingName = currentTrackName
                    currentlyPlayingArtist = currentArtistName
                    self.duration = duration
                    self.currentAlbumName = currentAlbumName
                    // This runs every time the menubar dropdown opens (onAppear), not just on a
                    // genuinely new track, so hardcoding 0 here zeroed the progress bar's anchor
                    // on every reopen. That only went unnoticed before because the lyric
                    // updater's next tick quickly overwrote it; past the last lyric line (where
                    // that updater has stopped) nothing corrects it again and it stuck at 0.
                    // Reading Spotify's live position keeps it right for both a new track
                    // (naturally ~0) and reopening mid-song.
                    if let livePosition = spotifyPlayer.currentTime {
                        self.currentTime = CurrentTimeWithStoredDate(currentTime: livePosition)
                    }
                    print(currentTrack)
                }
        }
    }
    
    #else
    func setCurrentProperties() {
        currentlyPlaying = spotifyPlayer.currentTrack?.uri?.spotifyProcessedUrl()
        currentlyPlayingName = spotifyPlayer.trackName
        currentlyPlayingArtist = spotifyPlayer.artistName
    }
    #endif

    // Pick the last line at or before playback, including duplicate timestamps.
    // Recompute after every wake instead of applying an index chosen before a seek.
    @discardableResult
    func updateLyricPosition(_ position: Double) -> Double? {
        guard position.isFinite else { return nil }
        let next = currentlyPlayingLyrics.firstIndex { $0.startTimeMS > position } ?? currentlyPlayingLyrics.count
        currentlyPlayingLyricsIndex = next > 0 ? next - 1 : nil
        guard next < currentlyPlayingLyrics.count else { return nil }
        return currentlyPlayingLyrics[next].startTimeMS - position
    }

    private func scheduleLyrics(at position: Double) {
        currentLyricsUpdaterTask?.cancel()
        let delay = updateLyricPosition(position + lyricTimingAdjustment)
        guard isPlaying, showLyrics, userDefaultStorage.hasOnboarded,
              !mustUpdateUrgent, !currentlyPlayingLyrics.isEmpty else { return }
        currentLyricsUpdaterTask = Task {
            var remaining = delay
            while !Task.isCancelled {
                // At the outro keep the final line and check for a missed repeat (#236).
                let wait = remaining ?? 5000
                // Bound the wait for players that miss a media notification.
                try await Task.sleep(for: .milliseconds(max(20, min(5000, wait))))
                try Task.checkCancellation()
                guard let live = currentPlayerInstance.currentTime, live.isFinite else { return }
                currentTime = CurrentTimeWithStoredDate(currentTime: live)
                remaining = updateLyricPosition(live + lyricTimingAdjustment)
            }
        }
    }

    func startLyricUpdater() {
        #if os(macOS)
        if currentPlayer == .spotify, isPlaying, currentlyPlayingLyricsIndex == nil,
           !currentlyPlayingLyrics.isEmpty, showLyrics, userDefaultStorage.hasOnboarded {
            currentLyricsDriftFix?.cancel()
            currentLyricsDriftFix = Task { try await spotifyPlayer.fixSpotifyLyricDrift() }
        }
        #endif
        resyncToPlayerPosition()
    }

    func stopLyricUpdater() {
        currentLyricsUpdaterTask?.cancel()
        currentLyricsDriftFix?.cancel()
    }

    func fetch(for trackID: String, _ trackName: String, checkCoreDataFirst: Bool = true) async -> [LyricLine]? {
        print("Fetch Called for trackID \(trackID), trackName \(trackName), checkCoreDataFirst: \(checkCoreDataFirst)")
        currentFetchTask?.cancel()
        networkFetchErrors = []
        // i don't set isFetching to true here to prevent "flashes" for CoreData fetches
        let task = Task { try await self.fetchLyrics(for: trackID, trackName, checkCoreDataFirst: checkCoreDataFirst) }
        currentFetchTask = task
        defer {
            // If a newer fetch has replaced this one, isFetching is that one's to turn off
            if currentFetchTask == task {
                currentFetchTask = nil
                isFetching = false
            }
        }
        do {
            let lines = try await task.value
            guard currentFetchTask == task, !task.isCancelled, currentlyPlaying == trackID else { return nil }
            return lines
        } catch {
            print("error \(error)")
            return nil
        }
    }
    
    func fetchLyrics(for trackID: String, _ trackName: String, checkCoreDataFirst: Bool) async throws -> [LyricLine] {
        try Task.checkCancellation()
        guard currentlyPlaying == trackID else { throw FetchError.staleTrack }

        if isCurrentSongInstrumental || isCurrentAlbumInstrumental { return [] }
        if checkCoreDataFirst, let lines = cachedLyrics(for: trackID) {
            amplitude.track(eventType: "CoreData Fetch")
            return lines
        }

        isFetching = true
        let result = await fetchAllNetworkLyrics()
        try Task.checkCancellation()
        guard currentlyPlaying == trackID else { throw FetchError.staleTrack }
        guard !result.lyrics.isEmpty else { return [] }
        try storeLyrics(result.lyrics, id: trackID, title: trackName)
        return result.lyrics
    }

    private func storeLyrics(_ lines: [LyricLine], id: String, title: String) throws {
        let context = coreDataContainer.viewContext
        let request: NSFetchRequest<SongObject> = SongObject.fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", id)
        if let song = try context.fetch(request).first {
            song.title = title
            song.downloadDate = .now
            song.lyricsWords = lines.map(\.words)
            song.lyricsTimestamps = lines.map(\.startTimeMS)
        } else {
            _ = SongObject(from: lines, with: context, trackID: id, trackName: title)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func cachedLyrics(for id: String) -> [LyricLine]? {
        // Existing empty rows represent explicit deletes or instrumental songs.
        if let lines = fetchFromCoreData(for: id) { return lines }
        #if os(macOS)
        // Old Spotify IDs are read aliases only. Refresh never overwrites a
        // Spotify record or changes the playing ID while a request is in flight.
        if currentPlayer == .appleMusic, let mapped = savedSpotifyMatch()?.spotifyID, !mapped.isEmpty {
            return fetchFromCoreData(for: mapped)
        }
        #endif
        return nil
    }

    func deleteSongLocalePairing(trackID: String) {
        do {
            let fetchRequest: NSFetchRequest<SongToLocale> = SongToLocale.fetchRequest()
            fetchRequest.predicate = NSPredicate(format: "id == %@", trackID)
            guard let object = try coreDataContainer.viewContext.fetch(fetchRequest).first else { return print("Translation: No songToLocale object could be deleted, doesn't exist for trackID \(trackID)") }
            coreDataContainer.viewContext.delete(object)
            try coreDataContainer.viewContext.save()
        } catch {
            print("Error deleting data: \(error)")
        }
    }

    func deleteLyric(trackID: String) {
        do {
            guard canEditTrack, trackID == currentlyPlaying, let title = currentlyPlayingName else { return }
            cancelLyricFetch()
            try storeLyrics([], id: trackID, title: title)
            clearDisplayedLyrics()
        } catch {
            print("Error deleting data: \(error)")
        }
    }

    private func clearDisplayedLyrics() {
        stopLyricUpdater()
        translationRun += 1
        isFetchingTranslation = false
        currentlyPlayingLyricsIndex = nil
        currentlyPlayingLyrics = []
        translatedLyric = []
        romanizedLyrics = []
        chineseConversionLyrics = []
        lyricsIsEmptyPostLoad = true
    }

    // Stop any lyric search that's still running, so it can't save or display over what the user just chose
    func cancelLyricFetch() {
        currentFetchTask?.cancel()
        currentFetchTask = nil
        networkFetchErrors = []
        isFetching = false
    }

    // MARK: Instrumental tracks

    private var instrumentalSongs = Set(UserDefaults.standard.stringArray(forKey: "instrumentalSongs") ?? []) {
        didSet { UserDefaults.standard.set(Array(instrumentalSongs), forKey: "instrumentalSongs") }
    }

    var isCurrentSongInstrumental: Bool {
        guard let id = currentlyPlaying else { return false }
        return instrumentalSongs.contains(id)
    }

    func setCurrentSongInstrumental(_ enabled: Bool) {
        guard canEditTrack, let id = currentlyPlaying else { return }
        if enabled { instrumentalSongs.insert(id) } else { instrumentalSongs.remove(id) }
        updateInstrumentalState()
    }

    // Song and album flags are independent. Neither changes saved lyrics.
    private func updateInstrumentalState() {
        cancelLyricFetch()
        clearDisplayedLyrics()
        guard !isCurrentSongInstrumental, !isCurrentAlbumInstrumental,
              let id = currentlyPlaying, userDefaultStorage.hasOnboarded else { return }
        if let lines = cachedLyrics(for: id) {
            setNewLyricsColorTranslationRomanizationAndStartUpdater(with: lines)
        } else {
            requestedTrackID = nil
            Task {
                guard currentlyPlaying == id, currentlyPlayingLyrics.isEmpty else { return }
                await onCurrentlyPlayingIDChange()
            }
        }
    }

    var instrumentalAlbums: [String] = UserDefaults.standard.stringArray(forKey: "instrumentalAlbums") ?? [] {
        didSet {
            UserDefaults.standard.set(instrumentalAlbums, forKey: "instrumentalAlbums")
        }
    }

    var currentAlbumInstrumentalKey: String? {
        guard let artist = currentlyPlayingArtist, let album = currentAlbumName, !artist.isEmpty, !album.isEmpty else {
            return nil
        }
        return "\(artist.lowercased())|\(album.lowercased())"
    }

    var isCurrentAlbumInstrumental: Bool {
        guard let key = currentAlbumInstrumentalKey else { return false }
        return instrumentalAlbums.contains(key)
    }

    func setCurrentAlbumInstrumental(_ isInstrumental: Bool) {
        guard canEditTrack, let key = currentAlbumInstrumentalKey else { return }
        if isInstrumental {
            if !instrumentalAlbums.contains(key) {
                instrumentalAlbums.append(key)
            }
        } else {
            instrumentalAlbums.removeAll { $0 == key }
        }
        updateInstrumentalState()
    }
    
    func fetchFromCoreData(for trackID: String) -> [LyricLine]? {
        let fetchRequest: NSFetchRequest<SongObject> = SongObject.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "id == %@", trackID) // Replace trackID with the desired value

        do {
            let results = try coreDataContainer.viewContext.fetch(fetchRequest)
            if let songObject = results.first {
                // Found the SongObject with the matching trackID
                let lyricsArray = zip(songObject.lyricsTimestamps, songObject.lyricsWords).map { LyricLine(startTime: $0, words: $1) }
                print("Found SongObject with ID:", songObject.id)
                return NetworkFetchReturn(lyrics: lyricsArray).cleaned(legacyTitle: songObject.title).lyrics
            } else {
                // No SongObject found with the given trackID
                print("No SongObject found with the provided trackID. \(trackID)")
            }
        } catch {
            print("Error fetching SongObject:", error)
        }
        return nil
    }
    
    #if os(macOS)
    func reloadTranslationConfigIfTranslating() -> Bool {
        if userDefaultStorage.translate {
            if translationSessionConfig == TranslationSession.Configuration(source: translationSourceLanguage, target: userLocaleLanguage) {
                translationSessionConfig?.invalidate()
            } else {
                translationSessionConfig = TranslationSession.Configuration(source: translationSourceLanguage, target: userLocaleLanguage)
            }
            return true
        } else {
            return false
        }
    }
    #endif
    
    func fetchTranslationSourceLanguage() {
        guard let currentlyPlaying else {
            print("Translation: ignoring translationSourceLang fetch due to nil currentlyPlaying")
            return
        }
        let fetchRequest: NSFetchRequest<SongToLocale> = SongToLocale.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "id == %@", currentlyPlaying) // Replace trackID with the desired value

        do {
            let results = try coreDataContainer.viewContext.fetch(fetchRequest)
            if let songToLocale = results.first?.locale {
                self.translationSourceLanguage = Locale.Language(identifier: songToLocale)
            } else {
                self.translationSourceLanguage = nil
            }
        } catch {
            print("Error fetching translationSourceLanguage:", error)
        }
    }
    
    #if os(macOS)
    func setNewLyricsColorTranslationRomanizationAndStartUpdater(with newLyrics: [LyricLine]) {
        // The index, translation and romanization all belong to the lyrics being replaced
        clearDisplayedLyrics()
        currentlyPlayingLyrics = newLyrics
        fetchTranslationSourceLanguage()
        let _ = reloadTranslationConfigIfTranslating()
//        romanizeDidChange()
        chinesePreferenceDidChange()
        // we romanize afterwards, in-case the chinese conversion array was populated
        romanizeDidChange()
        lyricsIsEmptyPostLoad = currentlyPlayingLyrics.isEmpty
        if isPlaying, !currentlyPlayingLyrics.isEmpty, showLyrics, userDefaultStorage.hasOnboarded {
            startLyricUpdater()
        }
    }
    
    @MainActor
    func uploadLocalLRCFile() async throws {
        guard let currentlyPlaying = currentlyPlaying, let currentlyPlayingName = currentlyPlayingName else {
            throw CancellationError()
        }
        let revision = trackRevision
        let lines = try await localFileUploadProvider.localFetch(for: currentlyPlaying, currentlyPlayingName)
        try Task.checkCancellation()
        guard revision == trackRevision else { return }
        _ = applyManualLyrics(lines, to: currentlyPlaying)
    }

    func applyManualLyrics(_ lines: [LyricLine], to target: String) -> Bool {
        guard canEditTrack, target == currentlyPlaying, let title = currentlyPlayingName,
              !isCurrentAlbumInstrumental, !isCurrentSongInstrumental else { return false }
        let clean = NetworkFetchReturn(lyrics: lines).cleaned().lyrics
        guard !clean.isEmpty else { return false }
        do {
            try storeLyrics(clean, id: target, title: title)
        } catch {
            return false
        }
        cancelLyricFetch()
        requestedTrackID = target
        setNewLyricsColorTranslationRomanizationAndStartUpdater(with: clean)
        return true
    }
    #endif
    
    func didOnboard() async {
        guard userDefaultStorage.hasOnboarded else { return }
        guard isPlayerRunning else {
            clearTrack()
            return
        }
        isPlaying = currentPlayerInstance.isPlaying
        setCurrentProperties()
        // Music may have announced the same ID before setup completed.
        await onCurrentlyPlayingIDChange()
    }
}

#if os(macOS)
// Apple Music Code
extension ViewModel {
    // Apple Music songs are saved under their names: Music's persistent ID changes between launches for
    // songs that aren't in the library
    func appleMusicSongID(artist: String?, name: String, album: String?) -> String {
        let id = "\(artist ?? "")|\(name)|\(album ?? "")"
        // 22 characters would pass for a Spotify ID
        return id.count == 22 ? id + "_" : id
    }

    private func savedSpotifyMatch() -> PersistentIDToSpotify? {
        guard let persistentID = appleMusicPlayer.persistentID, !persistentID.isEmpty else {
            return nil
        }
        let fetchRequest: NSFetchRequest<PersistentIDToSpotify> = PersistentIDToSpotify.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "persistentID == %@", persistentID)
        do {
            return try coreDataContainer.viewContext.fetch(fetchRequest).first
        } catch {
            print("Error fetching persistentIDToSpotify:", error)
            return nil
        }
    }
    
}
#endif
