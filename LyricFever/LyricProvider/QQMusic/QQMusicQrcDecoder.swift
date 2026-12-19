//
//  QQMusicQrcDecoder.swift
//  Lyric Fever
//
//  QQ Music's lyric_download.fcg returns a tiny XML envelope wrapping hex-encoded,
//  3DES+zlib-compressed "QRC" lyric content (word-timed, similar in spirit to Kugou's KRC but
//  with a different inline tag shape — see parseLyricLines below). The static 3DES
//  key and the custom DES bit-ordering it needs are ported in QQMusicDES.swift. Algorithm
//  ported from jkbhuan/qrc2lrc's qrc/decrypt.go (https://github.com/jkbhuan/qrc2lrc, MIT
//  licensed).
//
//  XML here is handled with plain string search rather than Foundation's XMLDocument/
//  XMLElement, since this file is compiled into the tvOS target too and those classes aren't
//  available there.
//
//  Derived from jkbhuan/qrc2lrc, Copyright (c) 2026 jkbhuan, used under the MIT License
//  (https://github.com/jkbhuan/qrc2lrc/blob/main/LICENSE).
//

import Foundation
import Compression

enum QQMusicQrcDecoder {
    private static let tripleDesKey: [UInt8] = Array("!@#)(*$%123ZXC!@!@#)(NHL".utf8)

    private static let qrcMarkers = ["<Lyric_1", "LyricContent", "<QrcInfos", "<QrcHeadInfo"]

    private static func looksLikeQRC(_ text: String) -> Bool {
        qrcMarkers.contains { text.contains($0) }
    }

    /// Extracts the text content of a simple, non-nested XML tag (e.g. "<content>HEX</content>"
    /// or "<content><![CDATA[HEX]]></content>") without a full XML parser.
    static func extractTagText(_ tag: String, from xml: String) -> String? {
        guard let openStart = xml.range(of: "<\(tag)") else { return nil }
        guard let openEnd = xml.range(of: ">", range: openStart.upperBound..<xml.endIndex) else { return nil }
        guard let closeStart = xml.range(of: "</\(tag)>", range: openEnd.upperBound..<xml.endIndex) else { return nil }
        var text = String(xml[openEnd.upperBound..<closeStart.lowerBound])
        if text.hasPrefix("<![CDATA[") && text.hasSuffix("]]>") {
            text = String(text.dropFirst(9).dropLast(3))
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func isStrictHex(_ candidate: String) -> Bool {
        guard !candidate.isEmpty, candidate.count % 2 == 0 else { return false }
        return candidate.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func hexDecode(_ hex: String) -> [UInt8]? {
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    /// Tries decompressing `data` as zlib/raw-deflate at every byte offset 0...8 — mirrors
    /// upstream's approach of tolerating a few different framings (plain zlib header, raw
    /// deflate, or a couple of stray leading bytes) without needing to know up front which
    /// framing a given response uses. Apple's Compression framework decodes raw deflate under
    /// the ".zlib" algorithm name (it doesn't expect the 2-byte zlib header/4-byte trailer), so
    /// skipping 0 bytes covers raw deflate and skipping 2 covers a standard zlib header.
    private static func tryInflate(_ data: [UInt8]) -> String? {
        guard !data.isEmpty else { return nil }
        let maxSkip = min(8, data.count - 1)
        for skip in 0...maxSkip {
            let slice = Data(data[skip...])
            guard let inflated = try? (slice as NSData).decompressed(using: .zlib) as Data,
                  let text = String(data: inflated, encoding: .utf8) else { continue }
            if looksLikeQRC(text) {
                return text
            }
        }
        return nil
    }

    /// Extracts a `LyricContent="..."` attribute value from a raw XML string without going
    /// through an XML parser (which would collapse the embedded newlines this attribute uses
    /// between lyric lines).
    private static func extractLyricContentAttribute(from xmlString: String) -> String? {
        let marker = "LyricContent=\""
        guard let markerRange = xmlString.range(of: marker) else { return nil }
        let afterMarker = xmlString[markerRange.upperBound...]

        var escaped = false
        var endQuote: String.Index?
        for idx in afterMarker.indices {
            let character = afterMarker[idx]
            if escaped {
                escaped = false
                continue
            }
            if character == "\\" {
                escaped = true
                continue
            }
            if character == "\"" {
                endQuote = idx
                break
            }
        }
        guard let endQuote else { return nil }
        let content = String(afterMarker[..<endQuote])
        return content.isEmpty ? nil : content
    }

    private static func unescapeXMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func normalize(_ content: String) -> String {
        content
            .replacingOccurrences(of: #"\s+(?=\[\d+,\d+\])"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\]\s+\["#, with: "]\n[", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decryptHexPayload(_ hex: String) -> String? {
        guard let bytes = hexDecode(hex) else { return nil }
        let decrypted = QQMusicDES.tripleDESDecryptECB(bytes, key: tripleDesKey)
        return tryInflate(decrypted)
    }

    /// Decrypts one hex-encoded QRC blob (the text of a `<content>`/`<contentts>` tag) into
    /// plain "[start,duration]<offset,duration,0>word" text, ready for KugouKrcDecoder's line
    /// parser.
    static func decrypt(hex: String) -> String? {
        let compact = hex.components(separatedBy: .whitespacesAndNewlines).joined()

        let decoded: String
        if isStrictHex(compact) {
            guard let decryptedText = decryptHexPayload(compact) else { return nil }
            decoded = decryptedText
        } else {
            decoded = compact
        }

        // Some responses are the bracket-timed QRC text directly; others wrap it in an XML
        // element carrying it as a LyricContent attribute.
        guard decoded.contains("<?xml") else {
            return decoded
        }
        guard let attribute = extractLyricContentAttribute(from: decoded) else {
            return decoded
        }
        return normalize(unescapeXMLEntities(attribute))
    }

    // [word-sync] "[1234,2000]Some(1234,300) (1534,20)text(1554,200)"
    //   -> LyricLine(startTime: 1234, words: "Some text", wordTimings: [Some@1234+300, " "@1534+20, text@1554+200])
    //
    // Unlike Kugou's KRC format (word-level tag BEFORE each word, as "<offset,duration,0>word"
    // — see KugouKrcDecoder), QQMusic's QRC format puts the tag AFTER each word/character, as
    // "word(offset,duration)", with no trailing ",0" field. The offsets are absolute song time
    // (not relative to the line start like KRC's). Confirmed against a live decrypt of a real
    // track rather than assumed from the upstream source.
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#, options: [.anchorsMatchLines])
    // Lazy text group, so a literal "(" or ")" in the lyrics (which get their own tag like any
    // other character) lands in the text rather than being mistaken for the start of a tag.
    private static let wordRegex = try! NSRegularExpression(pattern: #"(.*?)\((\d+),(\d+)\)"#)

    static func parseLyricLines(from qrcText: String) -> [LyricLine] {
        let fullRange = NSRange(qrcText.startIndex..., in: qrcText)
        let lineMatches = lineRegex.matches(in: qrcText, range: fullRange)

        return lineMatches.compactMap { match -> LyricLine? in
            guard let startRange = Range(match.range(at: 1), in: qrcText),
                  let contentRange = Range(match.range(at: 3), in: qrcText),
                  let startMs = Double(qrcText[startRange]) else {
                return nil
            }
            let content = String(qrcText[contentRange])
            let contentNSRange = NSRange(content.startIndex..., in: content)

            var wordTimings: [LyricWord] = []
            var consumedUpTo = content.startIndex
            for wordMatch in wordRegex.matches(in: content, range: contentNSRange) {
                guard let textRange = Range(wordMatch.range(at: 1), in: content),
                      let offsetRange = Range(wordMatch.range(at: 2), in: content),
                      let durationRange = Range(wordMatch.range(at: 3), in: content),
                      let matchRange = Range(wordMatch.range, in: content),
                      let offset = Double(content[offsetRange]),
                      let duration = Double(content[durationRange]) else { continue }
                consumedUpTo = matchRange.upperBound
                let text = String(content[textRange])
                guard !text.isEmpty else { continue }
                wordTimings.append(LyricWord(text: text, startTimeMS: offset, durationMS: duration))
            }
            // Any text after the last tag has no timing of its own; keep it in the line text.
            let trailing = String(content[consumedUpTo...])

            let words = (wordTimings.map(\.text).joined() + trailing).trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { return nil }
            return LyricLine(startTime: startMs, words: words, wordTimings: wordTimings.isEmpty ? nil : wordTimings)
        }
    }
}
