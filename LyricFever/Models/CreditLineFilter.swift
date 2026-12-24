//
//  CreditLineFilter.swift
//  Lyric Fever
//

import Foundation

/// Removes the song title and credit lines ("作词 : …", "Lyrics by: …") that some providers put in with the lyrics.
/// The keyword patterns follow LyricsX's default filter list.
enum CreditLineFilter {
    /// Lines matching any of these are removed wherever they are in the song.
    private static let creditPatterns: [NSRegularExpression] = [
        #"(by|title|song|album|artist|singer|lyrics)\s*[:：∶]"#,
        // LyricsX removes any line containing one of these; requiring a colon keeps lyrics that merely use the word
        #"(作詞|作词|作曲|編曲|编曲|収録|收录|演唱|歌手|歌曲|制作|製作|歌词|歌詞|翻譯|翻译|插曲|插入歌|主题歌|主題歌|片頭曲|片头曲|片尾曲|SoundTrack|アニメ).*[:：∶]"#,
        // URLs. Each part needs two characters, so that "U.S.A." survives
        #"\w{2,}(\.\w{2,}){2}"#,
        #"^\s*//\s*$"#,
        #"\d{8}"#,
        #"^\.$"#
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    /// A short Chinese or Japanese label and a colon, e.g. "吉他 : …" or "词：…". Only removed from the top of the song.
    private static let headerCredit = try! NSRegularExpression(pattern: #"^\s*(?=[^:：∶]*\p{Han})[^:：∶]{1,15}[:：∶]"#)

    static func strip(_ lyrics: [LyricLine], songName: String) -> [LyricLine] {
        var isInHeader = true
        return lyrics.filter { line in
            let words = line.words.trimmingCharacters(in: .whitespacesAndNewlines)
            // Blank lines don't end the header
            guard !words.isEmpty else { return true }
            if creditPatterns.contains(where: { matches($0, words) }) {
                return false
            }
            if isInHeader, matches(headerCredit, words) || isTitleLine(words, songName: songName) {
                return false
            }
            isInHeader = false
            return true
        }
    }

    /// "周杰伦 - 晴天" or "晴天 - 周杰伦"
    private static func isTitleLine(_ words: String, songName: String) -> Bool {
        // Players add suffixes such as "(feat. …)" or "- Remastered" that providers often leave out
        let baseName = songName.components(separatedBy: " (")[0].components(separatedBy: " - ")[0]
        return words.contains(" - ") && words.localizedCaseInsensitiveContains(baseName)
    }

    private static func matches(_ regex: NSRegularExpression, _ string: String) -> Bool {
        regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil
    }
}
