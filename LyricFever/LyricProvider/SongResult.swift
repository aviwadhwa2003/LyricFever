//
//  SongResult.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-09-06.
//

import Foundation


struct SongResult: Identifiable {
    let lyricType: String
    let songName: String
    let albumName: String
    let artistName: String
    let id = UUID()
    let lyrics: [LyricLine]
    /// Length of the track these lyrics belong to, where the provider says.
    var durationMS: Int? = nil

    /// Whether any line carries per-word timings.
    var isWordSynced: Bool {
        lyrics.contains { $0.wordTimings != nil }
    }
}
