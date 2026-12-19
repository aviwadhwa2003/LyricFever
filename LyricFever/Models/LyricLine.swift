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
        self.startTimeMS = TimeInterval(try container.decode(String.self, forKey: .startTimeMS))!
        self.words = try container.decode(String.self, forKey: .words)
        self.wordTimings = nil
    }

    init(startTime: TimeInterval, words: String, wordTimings: [LyricWord]? = nil) {
        self.startTimeMS = startTime
        self.words = words
        self.wordTimings = wordTimings
    }
}
