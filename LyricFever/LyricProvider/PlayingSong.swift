//
//  PlayingSong.swift
//  Lyric Fever
//
//  Adapted from Avi Wadhwa's PlayingSong and SearchRanking in LyricFever #256
//  (254ba7d, a1a38ea). The length comparison and accompaniment labels follow LyricsX.
//  Only automatic fetching filters results. Manual search remains unrestricted.
//

import Foundation

struct PlayingSong {
    let trackName: String
    let artistName: String
    let albumName: String
    let durationMS: Int?

    /// What to search a provider for: every word, without punctuation and "feat"/"ft".
    var searchTerm: String {
        "\(trackName) \(artistName)"
            .replacingOccurrences(of: #"['’]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(feat|ft)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\p{P}+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Keep the provider's ordering for ties. Check metadata before requesting lyrics.
    func ranked<T>(_ results: [T], score: (T) -> Double?) -> [T] {
        results.compactMap { result in score(result).map { (result, $0) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// Nil means we have too little evidence to accept this result automatically.
    func score(title: String, artist: String, album: String, durationMS length: Int?) -> Double? {
        // Bound edit-distance work when a provider sends malformed metadata.
        guard [trackName, artistName, albumName, title, artist, album].allSatisfy({ $0.utf8.count <= 1024 }),
              (length ?? 0) >= 0 else { return nil }
        let wanted = Self.title(trackName), found = Self.title(title)
        guard !wanted.name.isEmpty, !found.name.isEmpty, wanted.versions == found.versions else { return nil }
        let titleScore = TextSimilarity.editSimilarity(found.name, wanted.name)
            * (wanted.hasGuest == found.hasGuest ? 1 : 0.9)
        let artistScore = Self.nameSimilarity(artist, artistName)
        // In particular, matching just artist + album cannot rescue a wrong title.
        guard titleScore >= 0.8, artistScore >= 0.8 else { return nil }
        var total = 0.6 * titleScore + 0.4 * artistScore
        if !albumName.isEmpty, !album.isEmpty {
            total = 0.85 * total + 0.15 * Self.nameSimilarity(album, albumName)
        }
        // A few seconds can be rounding. Longer differences suggest a different edit.
        if let durationMS, durationMS > 0, let length, length > 0 {
            let off = abs(Double(length) - Double(durationMS)) / 1000
            total *= 1 - 0.25 * min(max(off - 2, 0) / 8, 1)
        }
        return total >= 0.8 ? total : nil
    }

    /// Words that make a title a different recording. A remaster is the same song, so it isn't one.
    private static let versionWords: Set<String> = ["remix", "mix", "live", "instrumental", "acoustic", "karaoke", "demo", "sped", "slowed", "cover", "inst", "acapella"]

    /// Version labels that aren't single words, or are written without spaces around them.
    private static let versionPhrases = ["off vocal", "off-vocal", "offvocal", "a capella", "伴奏", "无人声", "纯音乐", "伴唱", "卡拉ok", "现场", "演唱会", "翻唱", "混音", "加速", "慢速", "不插电", "radio edit", "extended edit"]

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

    /// Compare a single performer with complete credits, never arbitrary substrings.
    private static func nameSimilarity(_ found: String, _ wanted: String) -> Double {
        let found = folded(found), wanted = folded(wanted)
        guard !found.isEmpty, !wanted.isEmpty else { return 0 }
        if found == wanted { return 1 }
        func credits(_ name: String) -> [String] {
            name.components(separatedBy: CharacterSet(charactersIn: ",/&、;"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        if credits(found).contains(wanted) || credits(wanted).contains(found) { return 0.9 }
        return TextSimilarity.editSimilarity(found, wanted)
    }

    private static func folded(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // The Chinese providers write simplified characters where the player may have traditional ones.
        return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }
}
