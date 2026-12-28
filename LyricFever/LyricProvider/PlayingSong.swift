//
//  PlayingSong.swift
//  Lyric Fever
//
//  The one check automatic fetching makes before taking lyrics from a provider that searches by text.
//

import Foundation

struct PlayingSong {
    let trackName: String
    let artistName: String
    let albumName: String
    /// Length in milliseconds, or 0 if the player didn't say.
    let durationMS: Int

    /// How a result was found to be this song. Try every `names` result before any `otherScript` one.
    enum Match: CaseIterable {
        case names, otherScript
    }

    /// What to search a provider for: every word, without punctuation and "feat"/"ft".
    var searchTerm: String {
        "\(trackName) \(artistName)"
            .replacingOccurrences(of: #"['’]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(feat|ft)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\p{P}+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Nil if the result is another song.
    func match(title: String, artist: String, album: String, durationMS resultDurationMS: Int?) -> Match? {
        let result = SongResult(lyricType: "", songName: title, albumName: album, artistName: artist, lyrics: [], durationMS: resultDurationMS)
        let query = SearchRanking.Query(trackName: trackName, artistName: artistName, albumName: albumName, durationMS: durationMS)
        if SearchRanking.score(result, for: query) >= SearchRanking.goodMatch {
            return .names
        }
        // The player may romanize a Japanese or Chinese name that the provider writes in its own script.
        // Those can't be compared, so the other name, if it can be, and the length have to do.
        guard durationMS > 0, let resultDurationMS, abs(resultDurationMS - durationMS) <= 2000 else { return nil }
        let skipTitle = Self.isLatin(trackName) && Self.isJapaneseOrChinese(title)
        let skipArtist = Self.isLatin(artistName) && Self.isJapaneseOrChinese(artist)
        guard skipTitle || skipArtist,
              skipTitle || SearchRanking.titleSimilarity(title, trackName) >= SearchRanking.goodMatch,
              skipArtist || SearchRanking.nameSimilarity(artist, artistName) >= SearchRanking.goodMatch else { return nil }
        return .otherScript
    }

    private static func isJapaneseOrChinese(_ text: String) -> Bool {
        text.range(of: #"[\p{Hiragana}\p{Katakana}\p{Han}]"#, options: .regularExpression) != nil
    }

    private static func isLatin(_ text: String) -> Bool {
        !isJapaneseOrChinese(text) && text.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
    }
}
