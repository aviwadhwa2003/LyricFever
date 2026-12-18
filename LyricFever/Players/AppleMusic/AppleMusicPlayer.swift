//
//  AppleMusicPlayer.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-18.
//

import ScriptingBridge
import MusicKit
import AppKit

class AppleMusicPlayer: Player {
    var appleMusicScript: MusicApplication? = SBApplication(bundleIdentifier: "com.apple.Music")
    var persistentID: String? {
        appleMusicScript?.currentTrack?.persistentID
    }
    var alternativeID: String? {
        let baseID = (appleMusicScript?.currentTrack?.artist ?? "") + (appleMusicScript?.currentTrack?.name ?? "")
        return baseID.count == 22 ? baseID + "_" : baseID
    }
    
    var albumName: String? {
        appleMusicScript?.currentTrack?.album
    }
    var artistName: String? {
        appleMusicScript?.currentTrack?.artist
    }
    var trackName: String? {
        appleMusicScript?.currentTrack?.name
    }
    
    @MainActor
    var currentTime: TimeInterval? {
        guard let playerPosition = appleMusicScript?.playerPosition else {
            return nil
        }
        let viewmodel = ViewModel.shared
        return playerPosition * 1000 + 400 + (viewmodel.animatedDisplay ? 400 : 0) + (viewmodel.airplayDelay ?  -2000 : 0)
    }
    var duration: Int? {
        guard let seconds = appleMusicScript?.currentTrack?.duration.map(Int.init) else {
            print("Apple Music Player: Couldn't fetch duration")
            return nil
        }
        return seconds * 1000
    }
    
    var isAuthorized: Bool {
        guard isRunning else {
            return false
        }
        if appleMusicScript?.playerState?.rawValue == 0 {
            return false
        }
        return true
    }
    var isPlaying: Bool {
        appleMusicScript?.playerState == .playing
    }
    var isRunning: Bool {
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first != nil {
            return true
        } else {
            return false
        }
    }
    
    @MainActor func readVolume() async -> Int? {
        // Asking a closed player would launch it.
        guard isRunning else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [appleMusicScript] in
                var volume = appleMusicScript?.soundVolume
                // Without Automation permission every answer is zero, which isn't a volume.
                if volume == 0, appleMusicScript?.playerState?.rawValue == 0 { volume = nil }
                continuation.resume(returning: volume)
            }
        }
    }
    
    func setVolume(to newVolume: Double) {
        appleMusicScript?.setSoundVolume?(Int(newVolume))
    }
    // See SpotifyPlayer's equivalent methods — ScriptingBridge calls are a blocking Apple Event
    // round trip, dispatched off the main thread so they can't stall the button's own tap
    // handling/animation while waiting on Music.app.
    func togglePlayback() {
        DispatchQueue.global(qos: .userInitiated).async { [appleMusicScript] in
            appleMusicScript?.playpause?()
        }
    }
    func rewind() {
        DispatchQueue.global(qos: .userInitiated).async { [appleMusicScript] in
            appleMusicScript?.previousTrack?()
        }
    }
    func forward() {
        DispatchQueue.global(qos: .userInitiated).async { [appleMusicScript] in
            appleMusicScript?.nextTrack?()
        }
    }
    
    var artworkImage: NSImage?
    
//    var artworkImage: NSImage? {
//        guard let artworkImage = (appleMusicScript?.currentTrack?.artworks?().firstObject as? MusicArtwork)?.data else {
//            print("AppleMusicPlayer artworkImage: nil data")
//            return nil
//        }
//        return artworkImage
//    }
    
    func activate() {
        appleMusicScript?.activate()
    }
    var currentHoverItem: MenubarButtonHighlight = .activateAppleMusic
}
