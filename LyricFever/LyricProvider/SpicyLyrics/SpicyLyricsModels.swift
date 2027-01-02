//
//  SpicyLyricsModels.swift
//  Lyric Fever
//
//  Response shapes for https://developers.spicylyrics.org. All times are in seconds.
//

import Foundation

struct SpicyLyricsEnvelope<Body: Decodable>: Decodable {
    let Body: Body
}

struct SpicyLyricsBody: Decodable {
    let `Type`: String
    let source: String?
    let Content: [Entry]?
    let Lines: [Text]?
    let EndTime: Double?
    let UploadAttribution: Attribution?

    struct Text: Decodable {
        let Text: String?
    }

    struct Entry: Decodable {
        let `Type`: String?
        let Lead: Vocal?
        // Line-synced entries may carry these directly instead of under Lead.
        let Text: String?
        let StartTime: Double?
    }

    struct Vocal: Decodable {
        let Text: String?
        let StartTime: Double?
        let Syllables: [Syllable]?
    }

    struct Syllable: Decodable {
        let Text: String
        let StartTime: Double
        let EndTime: Double
        let IsPartOfWord: Bool?
    }

    struct Attribution: Decodable {
        let Uploader: User?
        let Maker: User?
    }

    struct User: Decodable {
        let username: String?
        let url: String?
    }

    /// Synced lines only; "Static" (untimed) lyrics give none.
    var lyrics: [LyricLine] {
        let lines: [LyricLine] = (Content ?? []).compactMap { entry in
            guard entry.`Type` == "Vocal" else { return nil }
            if let syllables = entry.Lead?.Syllables, !syllables.isEmpty {
                // IsPartOfWord glues a syllable to the one after it.
                let words = syllables.enumerated().map { index, syllable in
                    let needsSpace = !(syllable.IsPartOfWord ?? false) && index < syllables.count - 1
                    return LyricWord(text: syllable.Text + (needsSpace ? " " : ""),
                                     startTimeMS: syllable.StartTime * 1000,
                                     durationMS: max(syllable.EndTime - syllable.StartTime, 0) * 1000)
                }
                return LyricLine(startTime: (entry.Lead?.StartTime ?? syllables[0].StartTime) * 1000,
                                 words: words.map(\.text).joined(),
                                 wordTimings: words)
            }
            guard let text = entry.Lead?.Text ?? entry.Text,
                  let start = entry.Lead?.StartTime ?? entry.StartTime else { return nil }
            return LyricLine(startTime: start * 1000, words: text)
        }
        guard let last = lines.last, lines.allSatisfy({ LyricLine.isValidTimestamp($0.startTimeMS) }) else { return [] }
        // The API's terms require the credit to be shown with the lyrics. As a final line it is
        // cached along with them and appears in every lyrics view.
        let end = max((EndTime ?? 0) * 1000, last.startTimeMS + 1000)
        guard LyricLine.isValidTimestamp(end) else { return [] }
        return lines + [LyricLine(startTime: end, words: credit)]
    }

    private var credit: String {
        let providers = ["spicy_lyrics": "Spicy Lyrics", "apple_music": "Apple Music", "spotify": "Spotify", "musixmatch": "Musixmatch"]
        var parts = ["Lyrics: " + (source.map { providers[$0] ?? $0 } ?? "Spicy Lyrics")]
        if source == "spicy_lyrics" {
            for (role, user) in [("Made by", UploadAttribution?.Maker), ("Uploaded by", UploadAttribution?.Uploader)] {
                guard let name = user?.username else { continue }
                parts.append("\(role) \(name)" + (user?.url.map { " (\($0))" } ?? ""))
            }
            parts[0] = "Lyrics: Spicy Lyrics"
        } else if source != nil {
            parts[0] += " via Spicy Lyrics"
        }
        return parts.joined(separator: " · ")
    }
}

struct SpicyLyricsSearch: Decodable {
    let results: [Track]

    struct Track: Decodable {
        let id: String
        let title: String
        let artists: [String]
        let album: String?
        let tier: String
    }
}
