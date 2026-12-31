//
//  SpotifyPlayer.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-18.
//

import ScriptingBridge
import AppKit

class SpotifyPlayer: @MainActor Player {
    var spotifyScript: SpotifyApplication? = SBApplication(bundleIdentifier: "com.spotify.client")
    var trackID: String? {
        spotifyScript?.currentTrack?.spotifyUrl?.spotifyProcessedUrl()
    }
    
    var albumName: String? {
        spotifyScript?.currentTrack?.album
    }
    var artistName: String? {
        spotifyScript?.currentTrack?.artist
    }
    var trackName: String? {
        spotifyScript?.currentTrack?.name
    }
    
    @MainActor
    var currentTime: TimeInterval? {
        guard let playerPosition = spotifyScript?.playerPosition else {
            return nil
        }
        let viewmodel = ViewModel.shared
        return playerPosition * 1000 + (viewmodel.spotifyConnectDelay ? Double(viewmodel.userDefaultStorage.spotifyConnectDelayCount) : 0) + (viewmodel.animatedDisplay ? 400 : 0) + (viewmodel.airplayDelay ?  -2000 : 0)
    }
    
    @MainActor
    func seek(to time: TimeInterval) {
        // `currentTime` is the player's position plus the display offsets, so take those off.
        guard let now = currentTime, let position = spotifyScript?.playerPosition else { return }
        let offset = now - position * 1000
        spotifyScript?.setPlayerPosition?(max(0, time - offset) / 1000)
    }
    
    var duration: Int? {
        spotifyScript?.currentTrack?.duration
    }
    var isRunning: Bool {
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first != nil {
            return true
        } else {
            return false
        }
    }
    var isPlaying: Bool {
        spotifyScript?.playerState == .playing
    }
    var isAuthorized: Bool {
        guard isRunning else {
            return false
        }
//        print("Raw value player state \(String(describing: spotifyScript?.playerState?.rawValue))")
        if spotifyScript?.playerState?.rawValue == 0 {
            return false
        }
        return true
    }
    
    
    @MainActor
    func fixSpotifyLyricDrift() async throws {
        try await Task.sleep(nanoseconds: 2000000000)
        if isPlaying {
            print("LYRIC UPDATER'S LYRIC DRIFT FIX CALLED")
            spotifyScript?.play?()
        }
    }
    
    var volume: Int {
        spotifyScript?.soundVolume ?? 0
    }
    
    func decreaseVolume() {
        guard let soundVolume = spotifyScript?.soundVolume else {
            return
        }
        spotifyScript?.setSoundVolume?(soundVolume-5)
    }
    func increaseVolume() {
        guard let soundVolume = spotifyScript?.soundVolume else {
            return
        }
        spotifyScript?.setSoundVolume?(soundVolume+5)
    }
    func setVolume(to newVolume: Double) {
        spotifyScript?.setSoundVolume?(Int(newVolume))
    }
    // ScriptingBridge dispatches each of these as a blocking Apple Event round trip to Spotify,
    // which can take a few ms (sometimes more). Doing that on a background queue keeps the
    // call off the main thread so it can't stall the button's own tap handling/animation while
    // waiting on Spotify.
    func togglePlayback() {
        DispatchQueue.global(qos: .userInitiated).async { [spotifyScript] in
            spotifyScript?.playpause?()
        }
    }
    func rewind() {
        DispatchQueue.global(qos: .userInitiated).async { [spotifyScript] in
            spotifyScript?.previousTrack?()
        }
    }
    func forward() {
        DispatchQueue.global(qos: .userInitiated).async { [spotifyScript] in
            spotifyScript?.nextTrack?()
        }
    }
    
    var artworkImage: NSImage? {
        get async {
            guard let artworkUrlString = spotifyScript?.currentTrack?.artworkUrl, let artworkUrl = URL(string: artworkUrlString) else {
                print("\(#function) missing artworlUrl")
                return nil
            }
            do {
                let artwork = try await URLSession.shared.data(for: URLRequest(url: artworkUrl))
                return NSImage(data: artwork.0)
            } catch {
                print("\(#function) failed to download artwork \(error)")
                return nil
            }
        }
    }
    
    func activate() {
        spotifyScript?.activate()
    }
    var currentHoverItem: MenubarButtonHighlight = .activateSpotify
}
