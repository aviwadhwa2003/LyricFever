//
//  InstrumentalSignal.swift
//  Lyric Fever
//
//  How the Chinese providers say a song is instrumental: a placeholder line in place of the lyrics.
//

import Foundation
import StringMetric

extension Array where Element == LyricLine {
    /// True for NetEase's "纯音乐，请欣赏" (also seen as "此歌曲为没有填词的纯音乐，请您欣赏").
    var isInstrumentalPlaceholder: Bool {
        contains { $0.words.contains("纯音乐，请欣赏") || $0.words.contains("没有填词的纯音乐") }
    }
}

/// These providers match candidates loosely (e.g. same album and artist, or a title with "(Instrumental)"
/// added), which is too loose to stop searching for good. An instrumental signal only counts for the same title.
func isSameTitleAndArtist(_ title: String, _ artist: String, as otherTitle: String, by otherArtist: String) -> Bool {
    func normalized(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
    return normalized(title) == normalized(otherTitle)
        && normalized(artist).distance(between: normalized(otherArtist)) > 0.75
}
