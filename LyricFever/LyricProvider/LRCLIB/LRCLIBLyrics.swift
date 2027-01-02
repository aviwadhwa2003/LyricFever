//
//  LRCLIBLyrics.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import Foundation


struct LRCLIBLyrics: Decodable {
    let id: Int
    let name, trackName, artistName, albumName: String
    let duration: Double
    let instrumental: Bool
    let plainLyrics, syncedLyrics: String
    let lyrics: [LyricLine]
    
    enum CodingKeys: CodingKey {
        case id
        case name
        case trackName
        case artistName
        case albumName
        case duration
        case instrumental
        case plainLyrics
        case syncedLyrics
        case lyricsfile
//        case lyrics
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.trackName = try container.decode(String.self, forKey: .trackName)
        self.artistName = try container.decode(String.self, forKey: .artistName)
        self.albumName = try container.decode(String.self, forKey: .albumName)
        self.duration = try container.decode(Double.self, forKey: .duration)
        self.instrumental = try container.decode(Bool.self, forKey: .instrumental)
        // Either can be null, e.g. for plain-only entries.
        self.plainLyrics = try container.decodeIfPresent(String.self, forKey: .plainLyrics) ?? ""
        self.syncedLyrics = try container.decodeIfPresent(String.self, forKey: .syncedLyrics) ?? ""
        if instrumental {
            self.lyrics = []
        } else {
            // [word-sync] Prefer the Lyricsfile when it has word timings (or is all we have),
            // otherwise keep using the LRC.
            let lyricsfile = try container.decodeIfPresent(String.self, forKey: .lyricsfile)
            let fileLyrics = lyricsfile.flatMap { LRCLIBLyricsfile.decodeLyrics(input: $0) } ?? []
            let wordSyncedLineCount = fileLyrics.filter { $0.wordTimings != nil }.count
            if wordSyncedLineCount > 0 || syncedLyrics.isEmpty {
                print("LRCLIB: using Lyricsfile for \(trackName) (\(wordSyncedLineCount)/\(fileLyrics.count) lines word-synced)")
                self.lyrics = fileLyrics
            } else {
                print("LRCLIB: no word timings for \(trackName) (lyricsfile \(lyricsfile == nil ? "absent" : "has no word timings")), using line-synced LRC")
                self.lyrics = LyricsParser(lyrics: syncedLyrics).lyrics
            }
        }
//        self.lyrics = try container.decode([LyricLine].self, forKey: .lyrics)
    }
}
