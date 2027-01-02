//
//  MenubarLabelView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import AppKit
import SwiftUI

struct MenubarLabelView: View {
    @Environment(ViewModel.self) var viewmodel
    
    var menuBarTitle: String? {
        // Update message takes priority
        if viewmodel.mustUpdateUrgent {
            return String(localized: "⚠️ Please Update (Click Check Updates)")
        } else if viewmodel.userDefaultStorage.hasOnboarded {
            // Try to work through lyric logic if onboarded
            // NEW: Revert to song name if fullscreen / karaoke activated
            if !viewmodel.fullscreen, !viewmodel.userDefaultStorage.karaoke, viewmodel.isPlaying, viewmodel.showLyrics, let currentlyPlayingLyricsIndex = viewmodel.currentlyPlayingLyricsIndex, viewmodel.currentlyPlayingLyrics.indices.contains(currentlyPlayingLyricsIndex) {
                // Attempt to display translations
                if viewmodel.translatedLyric.indices.contains(currentlyPlayingLyricsIndex) {
                    // I don't localize, because I deliver the lyric verbatim
                    return viewmodel.translatedLyric[currentlyPlayingLyricsIndex]
                } else {
                    // Attempt to display Romanization
                    if viewmodel.romanizedLyrics.indices.contains(currentlyPlayingLyricsIndex) {
                        return viewmodel.romanizedLyrics[currentlyPlayingLyricsIndex]
                    } else if viewmodel.chineseConversionLyrics.indices.contains(currentlyPlayingLyricsIndex) {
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
            // Onboarded but app is not open
            return nil
        } else {
            // Hasn't onboarded
            return String(localized: "⚠️ Complete Setup (Click Settings)")
        }
    }

    @State private var widthBudget = MenubarText.widthBudget

    var body: some View {
        let title = menuBarTitle ?? ""
        let font = NSFont.menuBarFont(ofSize: 0)
        Group {
            if let text = MenubarText.fitted(title, limit: viewmodel.userDefaultStorage.truncationLength,
                                             width: widthBudget, font: font) {
                Text(verbatim: text)
                    .font(Font(font))
                    .accessibilityLabel(Text(verbatim: title))
            } else {
                Image(systemName: "music.note.list")
            }
        }
        .help(Text(verbatim: title))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            widthBudget = MenubarText.widthBudget
        }
    }
}
