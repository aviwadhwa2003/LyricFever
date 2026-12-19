//
//  NetworkFetchReturn.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-06.
//

struct NetworkFetchReturn {
    let lyrics: [LyricLine]
    let colorData: Int32?
    
    /// Whether lines like these are a song's lyrics. A single line is a provider's placeholder, such as
    /// NetEase's "instrumental" notice.
    static func areUsable(_ lines: [LyricLine]) -> Bool {
        lines.filter { !$0.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count > 1
    }

    func withoutBlankLines() -> NetworkFetchReturn {
        let filtered = lyrics.filter { !$0.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return NetworkFetchReturn(lyrics: filtered, colorData: colorData)
    }
}
