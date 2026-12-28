//
//  InstrumentalSignal.swift
//  Lyric Fever
//
//  How the Chinese providers say a song is instrumental: a placeholder line in place of the lyrics.
//

import Foundation

extension Array where Element == LyricLine {
    /// True for NetEase's "纯音乐，请欣赏" (also seen as "此歌曲为没有填词的纯音乐，请您欣赏").
    var isInstrumentalPlaceholder: Bool {
        contains { $0.words.contains("纯音乐，请欣赏") || $0.words.contains("没有填词的纯音乐") }
    }
}
