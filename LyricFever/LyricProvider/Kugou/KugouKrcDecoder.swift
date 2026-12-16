//
//  KugouKrcDecoder.swift
//  Lyric Fever
//
//  Kugou's lyric format ("KRC") is XOR-obfuscated + zlib-compressed, then further encodes
//  word-level timing within each line via <offset,duration,0>word tags, which are kept as
//  LyricLine.wordTimings alongside the plain line text. Ported from MxIris-LyricsX-Project/LyricsKit
//  (https://github.com/MxIris-LyricsX-Project/LyricsKit); the XOR key and zlib step in
//  particular are a direct port of KugouKrcDecrypter.swift from that project.
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation
import Compression

private let krcDecodeKey: [UInt8] = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105]
private let krcFlag: [UInt8] = Array("krc1".utf8)

enum KugouKrcDecoder {
    static func decryptToLRCLikeText(_ data: Data) -> String? {
        guard data.starts(with: krcFlag) else { return nil }

        var decrypted = data.dropFirst(4).enumerated().map { index, byte in
            byte ^ krcDecodeKey[index & 0b1111]
        }
        decrypted.removeFirst(2)

        guard let decompressed = try? (Data(decrypted) as NSData).decompressed(using: .zlib) else {
            return nil
        }
        return String(data: decompressed as Data, encoding: .utf8)
    }

    // [word-sync] "[1234,2000]<0,300,0>Some <300,200,0>text"
    //   -> LyricLine(startTime: 1234, words: "Some text", wordTimings: [Some @1234+300, text @1534+200])
    // Word offsets in KRC are relative to the line's start, so they're converted to absolute song
    // time here to match LyricWord's (and QQMusic's) convention.
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#, options: [.anchorsMatchLines])
    private static let inlineTagRegex = try! NSRegularExpression(pattern: #"<(\d+),(\d+),0>([^<]*)"#)

    static func parseLyricLines(from krcText: String) -> [LyricLine] {
        let fullRange = NSRange(krcText.startIndex..., in: krcText)
        let lineMatches = lineRegex.matches(in: krcText, range: fullRange)

        return lineMatches.compactMap { match -> LyricLine? in
            guard let startRange = Range(match.range(at: 1), in: krcText),
                  let contentRange = Range(match.range(at: 3), in: krcText),
                  let startMs = Double(krcText[startRange]) else {
                return nil
            }
            let content = String(krcText[contentRange])
            let (words, wordTimings) = parseContent(content, lineStartMs: startMs)
            guard !words.isEmpty else { return nil }
            return LyricLine(startTime: startMs, words: words, wordTimings: wordTimings)
        }
    }

    private static func parseContent(_ lineContent: String, lineStartMs: Double) -> (String, [LyricWord]?) {
        let range = NSRange(lineContent.startIndex..., in: lineContent)
        let matches = inlineTagRegex.matches(in: lineContent, range: range)
        guard !matches.isEmpty else {
            // No inline timing tags found — treat the whole line as plain text.
            return (lineContent.trimmingCharacters(in: .whitespaces), nil)
        }
        var result = ""
        var wordTimings: [LyricWord] = []
        for match in matches {
            guard let offsetRange = Range(match.range(at: 1), in: lineContent),
                  let durationRange = Range(match.range(at: 2), in: lineContent),
                  let textRange = Range(match.range(at: 3), in: lineContent),
                  let offset = Double(lineContent[offsetRange]),
                  let duration = Double(lineContent[durationRange]) else { continue }
            let text = String(lineContent[textRange])
            result += text
            guard !text.isEmpty else { continue }
            wordTimings.append(LyricWord(text: text, startTimeMS: lineStartMs + offset, durationMS: duration))
        }
        return (result.trimmingCharacters(in: .whitespaces), wordTimings.isEmpty ? nil : wordTimings)
    }
}
