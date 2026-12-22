//
//  AppleMusicTTMLParser.swift
//  Lyric Fever
//
//  Parses Apple Music TTML (both line-synced /lyrics and syllable-synced /syllable-lyrics) into [LyricLine].
//

import Foundation

enum AppleMusicTTMLParser {
    /// Parses a TTML XML string into time-sorted `LyricLine` items.
    /// Returns an empty array if the TTML is unsynced (`itunes:timing="None"`) or has no timed `<p>` elements.
    static func parse(_ ttml: String) -> [LyricLine] {
        guard let data = ttml.data(using: .utf8) else { return [] }
        let delegate = TTMLXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            return []
        }
        guard !delegate.isUnsynced else {
            return []
        }
        return delegate.lines.sorted { $0.startTimeMS < $1.startTimeMS }
    }

    /// Parses TTML timestamps like:
    /// - "01:23.456" -> 83456 ms
    /// - "00:01:23.456" -> 83456 ms
    /// - "12.345" or "12.345s" -> 12345 ms
    /// - "450ms" -> 450 ms
    static func parseTimestampToMS(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasSuffix("ms") {
            let numStr = String(trimmed.dropLast(2))
            return Double(numStr)
        }
        if trimmed.hasSuffix("s") {
            let numStr = String(trimmed.dropLast(1))
            if let seconds = Double(numStr) {
                return seconds * 1000.0
            }
            return nil
        }

        let parts = trimmed.split(separator: ":")
        switch parts.count {
        case 1:
            if let seconds = Double(parts[0]) {
                return seconds * 1000.0
            }
            return nil
        case 2:
            guard let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
            return (minutes * 60.0 + seconds) * 1000.0
        case 3:
            guard let hours = Double(parts[0]),
                  let minutes = Double(parts[1]),
                  let seconds = Double(parts[2]) else { return nil }
            return (hours * 3600.0 + minutes * 60.0 + seconds) * 1000.0
        default:
            return nil
        }
    }
}

private final class TTMLXMLDelegate: NSObject, XMLParserDelegate {
    private static let ignoredRoles: Set<String> = [
        "x-bg",
        "x-translation",
        "x-roman"
    ]

    var isUnsynced = false
    var lines: [LyricLine] = []

    private var inBody = false
    private var inParagraph = false
    private var currentParagraphStartMS: TimeInterval?
    private var currentParagraphText = ""
    private var currentWordTimings: [LyricWord] = []

    // Depth counter for skipped subtrees (e.g. x-bg, x-translation, x-roman)
    private var skipDepth = 0

    // Active timed <span> state (Apple Music leaf syllable/word span)
    private var activeSpanStartMS: TimeInterval?
    private var activeSpanEndMS: TimeInterval?
    private var activeSpanText = ""
    private var spanNestingDepth = 0

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let localName = elementName.split(separator: ":").last.map(String.init) ?? elementName

        if localName == "tt" {
            if let timing = attributeDict["itunes:timing"] ?? attributeDict["timing"],
               timing.caseInsensitiveCompare("None") == .orderedSame {
                isUnsynced = true
            }
            return
        }

        if localName == "body" {
            inBody = true
            return
        }

        guard inBody else { return }

        if skipDepth > 0 {
            skipDepth += 1
            return
        }

        if let role = attributeDict["ttm:role"] ?? attributeDict["role"],
           Self.ignoredRoles.contains(role) {
            skipDepth = 1
            return
        }

        if localName == "p" {
            inParagraph = true
            currentParagraphText = ""
            currentWordTimings = []
            if let begin = attributeDict["begin"] {
                currentParagraphStartMS = AppleMusicTTMLParser.parseTimestampToMS(begin)
            } else {
                currentParagraphStartMS = nil
            }
            return
        }

        if inParagraph && localName == "span" {
            spanNestingDepth += 1
            if let beginStr = attributeDict["begin"],
               let startMS = AppleMusicTTMLParser.parseTimestampToMS(beginStr) {
                activeSpanStartMS = startMS
                if let endStr = attributeDict["end"] {
                    activeSpanEndMS = AppleMusicTTMLParser.parseTimestampToMS(endStr)
                } else {
                    activeSpanEndMS = nil
                }
                activeSpanText = ""
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inBody, inParagraph, skipDepth == 0 else { return }

        if activeSpanStartMS != nil {
            activeSpanText.append(string)
        } else {
            // Preserve inter-span whitespace (e.g. spaces between English word spans)
            // and plain text inside line-synced <p> tags.
            let cleaned = string.replacingOccurrences(of: "\n", with: " ")
                                .replacingOccurrences(of: "\r", with: "")
            if !currentWordTimings.isEmpty,
               cleaned.trimmingCharacters(in: .whitespaces).isEmpty,
               !cleaned.isEmpty {
                // Attach separating space to the previous word for accurate word-sync rendering
                if let last = currentWordTimings.popLast() {
                    currentWordTimings.append(
                        LyricWord(
                            text: last.text + " ",
                            startTimeMS: last.startTimeMS,
                            durationMS: last.durationMS
                        )
                    )
                }
                currentParagraphText.append(" ")
            } else {
                currentParagraphText.append(cleaned)
            }
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let localName = elementName.split(separator: ":").last.map(String.init) ?? elementName

        if localName == "body" {
            inBody = false
            return
        }

        guard inBody else { return }

        if skipDepth > 0 {
            skipDepth -= 1
            return
        }

        if inParagraph && localName == "span" {
            if let startMS = activeSpanStartMS {
                let text = activeSpanText.replacingOccurrences(of: "\n", with: " ")
                                         .replacingOccurrences(of: "\r", with: "")
                if !text.isEmpty {
                    let durationMS = max(0, (activeSpanEndMS ?? startMS) - startMS)
                    currentWordTimings.append(
                        LyricWord(text: text, startTimeMS: startMS, durationMS: durationMS)
                    )
                    currentParagraphText.append(text)
                    if currentParagraphStartMS == nil {
                        currentParagraphStartMS = startMS
                    }
                }
                activeSpanStartMS = nil
                activeSpanEndMS = nil
                activeSpanText = ""
            }
            spanNestingDepth = max(0, spanNestingDepth - 1)
            return
        }

        if localName == "p", inParagraph {
            inParagraph = false
            let normalized = currentParagraphText
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if let startMS = currentParagraphStartMS, !normalized.isEmpty {
                let timings: [LyricWord]? = currentWordTimings.isEmpty ? nil : currentWordTimings
                lines.append(LyricLine(startTime: startMS, words: normalized, wordTimings: timings))
            }
            currentParagraphStartMS = nil
            currentParagraphText = ""
            currentWordTimings = []
        }
    }
}
