//
//  MenubarLabelView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import AppKit
import SwiftUI

enum MenubarText {
    static let lengths = Array(stride(from: 10, through: 60, by: 10))

    // AppKit doesn't report how much room other status items leave. Reserve at
    // least half of the space to the right of a notch for other items and use
    // the narrowest screen, since the same title appears on every display.
    @MainActor static var widthBudget: CGFloat {
        NSScreen.screens.map { screen in
            let right = screen.auxiliaryTopRightArea?.width ?? screen.frame.width / 2
            return min(screen.frame.width / 4, right / 2) - 16
        }.min() ?? 300
    }

    static func fitted(_ title: String, limit: Int, width: CGFloat, font: NSFont) -> String? {
        let line = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !line.isEmpty, limit > 0 else { return nil }
        func fits(_ candidate: String) -> Bool {
            ceil((candidate as NSString).size(withAttributes: [.font: font]).width) <= width
        }
        // Work in Characters to keep combining marks and emoji sequences intact.
        let prefix = line.prefix(min(limit, 60))
        if prefix.endIndex == line.endIndex, fits(line) { return line }
        var lower = 1
        var upper = prefix.count
        var best: String?
        while lower <= upper {
            let mid = (lower + upper) / 2
            let candidate = prefix.prefix(mid).trimmingCharacters(in: .whitespaces) + "…"
            if fits(candidate) {
                best = candidate
                lower = mid + 1
            } else {
                upper = mid - 1
            }
        }
        return best
    }
}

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
