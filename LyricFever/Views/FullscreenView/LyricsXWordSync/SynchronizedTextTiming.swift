//
//  SynchronizedTextTiming.swift
//  Lyric Fever
//
//  Written for Lyric Fever. LyricsX's word-sync files take their per-word timing from LyricsKit's
//  `LyricsLine.Attachments.SynchronizedTextTiming`; this is the same shape, filled from
//  `LyricLine.wordTimings`.
//

import Foundation

extension AppleMusicLyrics {
    /// When each word (and optionally each syllable) of one line is sung. Times are in seconds from
    /// the start of the line; character ranges count `Character`s in the line's text.
    struct SynchronizedTextTiming {
        struct Syllable {
            var characterRange: Range<Int>
            var timeRange: Range<TimeInterval>
        }

        struct Word {
            var characterRange: Range<Int>
            var timeRange: Range<TimeInterval>
            var syllables: [Syllable] = []
        }

        var words: [Word]

        var duration: TimeInterval {
            words.map(\.timeRange.upperBound).max() ?? 0
        }

        /// Ranges must be ordered, non-overlapping and inside the line.
        func isValid(forCharacterCount count: Int) -> Bool {
            guard !words.isEmpty else { return false }
            var previousEnd = 0
            for word in words {
                guard word.characterRange.lowerBound >= previousEnd,
                      word.characterRange.upperBound <= count,
                      !word.characterRange.isEmpty,
                      word.timeRange.lowerBound <= word.timeRange.upperBound
                else { return false }
                var syllableEnd = word.characterRange.lowerBound
                for syllable in word.syllables {
                    guard syllable.characterRange.lowerBound >= syllableEnd,
                          syllable.characterRange.upperBound <= word.characterRange.upperBound,
                          !syllable.characterRange.isEmpty
                    else { return false }
                    syllableEnd = syllable.characterRange.upperBound
                }
                previousEnd = word.characterRange.upperBound
            }
            return true
        }
    }
}

extension LyricLine {
    /// Word timing for the CALayer line renderer, relative to this line's start. `nil` when the line
    /// is line-synced only, or when the words don't spell the line's text (a mismatch the renderer
    /// would mis-slice).
    var synchronizedTextTiming: AppleMusicLyrics.SynchronizedTextTiming? {
        guard let wordTimings, !wordTimings.isEmpty else { return nil }
        let characters = Array(words)
        var cursor = 0
        var result: [AppleMusicLyrics.SynchronizedTextTiming.Word] = []
        for word in wordTimings {
            let wordCharacters = Array(word.text)
            guard !wordCharacters.isEmpty else { continue }
            // Skip whitespace the provider left out of the word text.
            while cursor < characters.count, characters[cursor].isWhitespace,
                  characters[cursor] != wordCharacters[0] { cursor += 1 }
            guard cursor + wordCharacters.count <= characters.count,
                  Array(characters[cursor ..< cursor + wordCharacters.count]) == wordCharacters
            else { return nil }
            let start = (word.startTimeMS - startTimeMS) / 1000
            let end = start + word.durationMS / 1000
            result.append(.init(characterRange: cursor ..< cursor + wordCharacters.count,
                                timeRange: start ..< max(start, end)))
            cursor += wordCharacters.count
        }
        let timing = AppleMusicLyrics.SynchronizedTextTiming(words: result)
        return timing.isValid(forCharacterCount: characters.count) ? timing : nil
    }
}
