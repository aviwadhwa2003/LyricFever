//
//  SearchRanking.swift
//  Lyric Fever
//
//  Orders search results by how closely they match what was searched for, and tells automatic fetching
//  which are the playing song. The length comparison and the list of accompaniment labels take after
//  LyricsKit's quality score (LyricsX).
//

import Foundation

enum SearchRanking {
    struct Query {
        var trackName = ""
        var artistName = ""
        var albumName = ""
        /// Length of the playing song, or 0 if unknown.
        var durationMS = 0
    }

    /// Results at or above this are taken to be the song asked for. Word sync only reorders within
    /// that group, or within the rest, so a word-synced wrong song never goes above the right one.
    static let goodMatch = 0.8

    /// 0...1: the title counts most, then the artist, then the album if one was searched for.
    static func score(_ result: SongResult, for query: Query) -> Double {
        var total = 0.6 * titleSimilarity(result.songName, query.trackName)
            + 0.4 * nameSimilarity(result.artistName, query.artistName)
        // Providers that return no album are neither helped nor hurt by it.
        if !query.albumName.isEmpty, !result.albumName.isEmpty {
            total = 0.85 * total + 0.15 * nameSimilarity(result.albumName, query.albumName)
        }
        // A track of another length is likely another edit, timed differently. Two seconds is rounding;
        // from ten seconds out the penalty is in full, enough to drop it from the good matches.
        if query.durationMS > 0, let duration = result.durationMS, duration > 0 {
            let off = Double(abs(duration - query.durationMS)) / 1000
            total *= 1 - 0.25 * min(max(off - 2, 0) / 8, 1)
        }
        return total
    }

    /// Best match first. Ties keep the order the providers returned them in.
    static func sorted(_ results: [SongResult], for query: Query, prioritizeWordSync: Bool) -> [SongResult] {
        results.enumerated()
            .map { (index: $0.offset, result: $0.element, score: score($0.element, for: query), wordSynced: $0.element.isWordSynced) }
            .sorted { a, b in
                if prioritizeWordSync {
                    let aGood = a.score >= goodMatch, bGood = b.score >= goodMatch
                    if aGood != bGood { return aGood }
                    if a.wordSynced != b.wordSynced { return a.wordSynced }
                }
                if a.score != b.score { return a.score > b.score }
                return a.index < b.index
            }
            .map(\.result)
    }

    /// Words that make a title a different recording. A remaster is the same song, so it isn't one.
    private static let versionWords: Set<String> = ["remix", "mix", "live", "instrumental", "acoustic", "karaoke", "demo", "sped", "slowed", "cover", "inst", "acapella"]

    /// Version labels that aren't single words, or are written without spaces around them.
    private static let versionPhrases = ["off vocal", "off-vocal", "offvocal", "a capella", "伴奏", "无人声", "纯音乐", "伴唱", "卡拉ok"]

    static func titleSimilarity(_ found: String, _ wanted: String) -> Double {
        let found = title(found), wanted = title(wanted)
        let similarity = TextSimilarity.editSimilarity(found.name, wanted.name)
        if found.versions != wanted.versions { return similarity * 0.6 }
        // "Song" rather than "Song (with Guest)" is close, but not as good.
        return found.hasGuest == wanted.hasGuest ? similarity : similarity * 0.9
    }

    /// The title without its remaster tag, featured artists or version note, and the version words
    /// that note carried, and whether it named a guest.
    private static func title(_ raw: String) -> (name: String, versions: Set<String>, hasGuest: Bool) {
        var name = folded(raw)
        var notes: [String] = []
        // "(…)", "[…]", a trailing " - …", and "feat. …" outside brackets.
        for pattern in [#"[\(\[（【][^\)\]）】]*[\)\]）】]"#, #" - .*$"#, #" (feat\.?|ft\.|with|\+) .*$"#] {
            while let range = name.range(of: pattern, options: .regularExpression) {
                notes.append(String(name[range]))
                name.removeSubrange(range)
            }
        }
        let words = notes.flatMap { $0.split { !$0.isLetter }.map(String.init) }
        let hasGuest = !Set(["feat", "ft", "with"]).isDisjoint(with: words) || notes.contains { $0.hasPrefix(" + ") }
        let phrases = versionPhrases.filter { phrase in notes.contains { $0.contains(phrase) } }
        return (name.trimmingCharacters(in: .whitespaces), versionWords.intersection(words).union(phrases), hasGuest)
    }

    /// An artist or album name: one inside the other ("A" and "A, B") is nearly as good as equal.
    static func nameSimilarity(_ found: String, _ wanted: String) -> Double {
        let found = folded(found), wanted = folded(wanted)
        let similarity = TextSimilarity.editSimilarity(found, wanted)
        guard !found.isEmpty, !wanted.isEmpty, found.contains(wanted) || wanted.contains(found) else { return similarity }
        return max(similarity, 0.9)
    }

    private static func folded(_ text: String) -> String {
        let text = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // The Chinese providers write simplified characters where the player may have traditional ones.
        return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }
}
