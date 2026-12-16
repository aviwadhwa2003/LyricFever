//
//  NetEaseYrcParser.swift
//  Lyric Fever
//
//  Parses NetEase's "yrc" lyrics, their word-by-word format:
//
//      [1234,2000](1234,300,0)Some (1534,200,0)text
//
//  i.e. `[lineStartMs,lineDurationMs]` followed by `(wordStartMs,wordDurationMs,0)word`
//  fragments. Unlike KRC, word start times are already absolute song time. Not every song
//  has a yrc; callers fall back to the plain lrc. Header lines like
//  `{"t":0,"c":[{"tx":"Composer: "}]}` don't match the line pattern and are skipped.
//
//  Based on the YRC parsing in MxIris-LyricsX-Project/LyricsKit's NetEaseKLyricParser.swift
//  (https://github.com/MxIris-LyricsX-Project/LyricsKit).
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation

enum NetEaseYrcParser {
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#, options: [.anchorsMatchLines])
    private static let wordRegex = try! NSRegularExpression(pattern: #"\((\d+),(\d+),0\)([^(]*)"#)

    static func parseLyricLines(from yrcText: String) -> [LyricLine] {
        let fullRange = NSRange(yrcText.startIndex..., in: yrcText)
        return lineRegex.matches(in: yrcText, range: fullRange).compactMap { match -> LyricLine? in
            guard let startRange = Range(match.range(at: 1), in: yrcText),
                  let contentRange = Range(match.range(at: 3), in: yrcText),
                  let lineStartMs = Double(yrcText[startRange]) else {
                return nil
            }
            let content = String(yrcText[contentRange])
            let contentNSRange = NSRange(content.startIndex..., in: content)

            var text = ""
            var words: [LyricWord] = []
            for wordMatch in wordRegex.matches(in: content, range: contentNSRange) {
                guard let startRange = Range(wordMatch.range(at: 1), in: content),
                      let durationRange = Range(wordMatch.range(at: 2), in: content),
                      let textRange = Range(wordMatch.range(at: 3), in: content),
                      let start = Double(content[startRange]),
                      let duration = Double(content[durationRange]) else { continue }
                let fragment = String(content[textRange])
                text += fragment
                guard !fragment.isEmpty else { continue }
                words.append(LyricWord(text: fragment, startTimeMS: start, durationMS: duration))
            }

            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            return LyricLine(startTime: words.first?.startTimeMS ?? lineStartMs, words: trimmed, wordTimings: words.isEmpty ? nil : words)
        }
    }
}
