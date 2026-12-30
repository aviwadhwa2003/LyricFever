//
//  LyricLineTiming.swift
//  Lyric Fever
//
//  Which lines are active at a given moment, for word-synced lyrics. Pure functions of the song
//  position, so a seek or a pause can't leave anything stale. Line-synced lyrics have no word
//  end times to go by, and simply follow the player's index.
//

#if os(macOS)
import Foundation

struct LyricLineTiming: Equatable {
    /// The line treated as current.
    var current: Int?
    /// The current line, plus any earlier ones still finishing their words.
    var singing: Set<Int>
    /// The line to hold at the anchor.
    var anchor: Int?

    /// Apple Music moves to the next line about 1s before its first word (measured: the scroll
    /// starts ~1.0s ahead and has mostly settled ~0.45s before the word), once the line before it
    /// has been sung. The player's own index only advances 400ms ahead.
    private static let nextLineLeadMS: TimeInterval = 1000

    init(lyrics: [LyricLine], playerIndex: Int?, time: TimeInterval) {
        let current = playerIndex.map { Self.advanced($0, in: lyrics, time: time) }
        var singing: Set<Int> = []
        if let current, lyrics.indices.contains(current) {
            singing.insert(current)
            // Looking back only: a line stays exactly as long as its own words are still going.
            var i = current - 1
            while i >= 0, let end = Self.end(of: lyrics[i]), time < end {
                singing.insert(i)
                i -= 1
            }
        }
        self.current = current
        self.singing = singing

        // While an earlier line is sung over the current one, stay on it so it isn't pushed away.
        // Only a real overlap counts: the index advancing early alone shouldn't delay the scroll.
        if let current, lyrics.indices.contains(current) {
            let start = lyrics[current].startTimeMS
            anchor = singing.filter { $0 < current && (Self.end(of: lyrics[$0]) ?? 0) > start }.min() ?? current
        } else {
            anchor = current
        }
    }

    /// A fully sung line hands over to the next one early, never before it has finished.
    private static func advanced(_ index: Int, in lyrics: [LyricLine], time: TimeInterval) -> Int {
        let next = index + 1
        guard lyrics.indices.contains(index), lyrics.indices.contains(next),
              let end = end(of: lyrics[index]) else { return index }
        let nextStart = lyrics[next].wordTimings?.first?.startTimeMS ?? lyrics[next].startTimeMS
        return time >= max(end, nextStart - nextLineLeadMS) ? next : index
    }

    private static func end(of line: LyricLine) -> TimeInterval? {
        line.wordTimings?.last.map { $0.startTimeMS + $0.durationMS }
    }
}
#endif
