//
//  LyricLine.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import Foundation

/// [word-sync] One word (or CJK character) of a line, with when it's sung. Only some providers (QQMusic,
/// Kugou, LRCLIB) carry this — everything else is line-synced only, and leaves `LyricLine.wordTimings` nil.
struct LyricWord: Codable, Hashable {
    let text: String
    /// Absolute position in the song, in milliseconds (not relative to the line).
    let startTimeMS: TimeInterval
    let durationMS: TimeInterval
}

struct LyricLine: Decodable, Hashable {
    /// Milliseconds. Allow recordings up to ~25 days while keeping conversions to
    /// whole seconds and nanoseconds well within their integer ranges.
    static func isValidTimestamp(_ value: TimeInterval) -> Bool {
        value.isFinite && (0...Double(Int32.max)).contains(value)
    }

    let startTimeMS: TimeInterval
    let words: String
    let wordTimings: [LyricWord]?
    let id = UUID()

    enum CodingKeys: String, CodingKey {
        case startTimeMS = "startTimeMs"
        case words
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawTime = try container.decode(String.self, forKey: .startTimeMS)
        guard let time = TimeInterval(rawTime), Self.isValidTimestamp(time) else {
            throw DecodingError.dataCorruptedError(forKey: .startTimeMS, in: container,
                                                   debugDescription: "Invalid lyric timestamp")
        }
        self.startTimeMS = time
        self.words = try container.decode(String.self, forKey: .words)
        self.wordTimings = nil
    }

    init(startTime: TimeInterval, words: String, wordTimings: [LyricWord]? = nil) {
        self.startTimeMS = startTime
        self.words = words
        // If only the word timing is corrupt, the line is still usable.
        self.wordTimings = wordTimings.flatMap { words in
            words.allSatisfy {
                Self.isValidTimestamp($0.startTimeMS) && Self.isValidTimestamp($0.durationMS)
            } ? words : nil
        }
    }
}

extension Array where Element == LyricLine {
    // Lines are sorted by cleaned(). At a shared timestamp use the last line.
    func lyricPosition(at milliseconds: TimeInterval) -> (index: Int?, wait: TimeInterval?) {
        guard milliseconds.isFinite else { return (nil, nil) }
        let next = firstIndex { $0.startTimeMS > milliseconds } ?? count
        let index = next > 0 ? next - 1 : nil
        let wait = next < count ? self[next].startTimeMS - milliseconds : nil
        return (index, wait)
    }
}
