//
//  LRCLIBLyricsfile.swift
//  Lyric Fever
//
//  [word-sync] LRCLIB's "Lyricsfile" YAML format, the only place it exposes word timings
//  (`syncedLyrics` is still line-synced LRC). Spec: https://github.com/tranxuanthang/lyricsfile
//

import Foundation
import Yams

struct LRCLIBLyricsfile: Decodable {
    let version: String
    let lines: [Line]?

    struct Line: Decodable {
        let text: String
        let start_ms: Int
        let end_ms: Int?
        let words: [Word]?
    }

    struct Word: Decodable {
        let text: String
        let start_ms: Int
        let end_ms: Int?
    }

    /// Returns nil if the document can't be parsed or is a version we don't know.
    static func decodeLyrics(input: String) -> [LyricLine]? {
        guard let file = try? YAMLDecoder().decode(LRCLIBLyricsfile.self, from: input),
              file.version == "1.0" else {
            return nil
        }
        let lines = (file.lines ?? []).filter { LyricLine.isValidTimestamp(Double($0.start_ms)) }
            .sorted { $0.start_ms < $1.start_ms }

        return lines.enumerated().map { index, line in
            // Bound starts before adding 500 for a missing end or subtracting the start.
            let words = (line.words ?? []).filter { LyricLine.isValidTimestamp(Double($0.start_ms)) }
            let nextLineStart = index + 1 < lines.count ? lines[index + 1].start_ms : nil
            let timings = words.enumerated().map { wordIndex, word in
                // end_ms is optional (and usually omitted): a word then lasts until the next
                // word starts. The last word of a line falls back to the line's end.
                let nextWordStart = wordIndex + 1 < words.count ? words[wordIndex + 1].start_ms : nil
                let end = word.end_ms ?? nextWordStart ?? line.end_ms ?? nextLineStart ?? word.start_ms + 500
                return LyricWord(text: word.text,
                                 startTimeMS: TimeInterval(word.start_ms),
                                 durationMS: max(TimeInterval(end) - TimeInterval(word.start_ms), 0))
            }
            return LyricLine(startTime: TimeInterval(line.start_ms),
                             words: line.text,
                             wordTimings: timings.isEmpty ? nil : timings)
        }
    }
}
