//
//  NetworkFetchReturn.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-06.
//

struct NetworkFetchReturn {
    let lyrics: [LyricLine]

    // Old manual imports included a synthetic tail. Ignore it on read so the
    // original store remains intact. A single real line is still a valid lyric.
    func cleaned(legacyTitle: String? = nil) -> NetworkFetchReturn {
        var lines = lyrics.filter {
            LyricLine.isValidTimestamp($0.startTimeMS) && !$0.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if let legacyTitle, lines.count > 1, lines.last?.words == "Now Playing: \(legacyTitle)" {
            lines.removeLast()
        }
        return NetworkFetchReturn(lyrics: lines.sorted { $0.startTimeMS < $1.startTimeMS })
    }
}
