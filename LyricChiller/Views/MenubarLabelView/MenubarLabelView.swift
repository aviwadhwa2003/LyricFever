//
//  MenubarLabelView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import SwiftUI

struct MenubarLabelView: View {
    @Environment(ViewModel.self) var viewmodel
    
    var menuBarTitle: String? {
        // Try to work through lyric logic if onboarded
        // Revert to song name in fullscreen mode, where lyrics are shown in the window.
        if !viewmodel.fullscreen, viewmodel.isPlaying, viewmodel.showLyrics, let currentlyPlayingLyricsIndex = viewmodel.currentlyPlayingLyricsIndex {
            // Attempt to display translations
            // Implicit assumption: translatedLyric.count == currentlyPlayingLyrics.count
            if viewmodel.translationExists {
                // I don't localize, because I deliver the lyric verbatim
                return viewmodel.translatedLyric[currentlyPlayingLyricsIndex]
            } else {
                // Attempt to display Romanization
                if !viewmodel.romanizedLyrics.isEmpty {
                    return viewmodel.romanizedLyrics[currentlyPlayingLyricsIndex]
                } else if !viewmodel.chineseConversionLyrics.isEmpty {
                    return viewmodel.chineseConversionLyrics[currentlyPlayingLyricsIndex]
                } else {
                    return viewmodel.currentlyPlayingLyrics[currentlyPlayingLyricsIndex].words
                }
            }
        // Backup: Display name and artist
        } else if viewmodel.userDefaultStorage.showSongDetailsInMenubar, let currentlyPlayingName = viewmodel.currentlyPlayingName, let currentlyPlayingArtist = viewmodel.currentlyPlayingArtist {
            if viewmodel.isPlaying {
                return String(localized: "Now Playing: \(currentlyPlayingName) - \(currentlyPlayingArtist)")
            } else {
                return String(localized: "Now Paused: \(currentlyPlayingName) - \(currentlyPlayingArtist)")
            }
        }
        // No song details are available.
        return nil
    }

    var body: some View {
        Group {
            if let menuBarTitle {
                Text(menuBarTitle.trunc())
            } else {
                Image(systemName: "music.note.list")
            }
        }
    }
}
