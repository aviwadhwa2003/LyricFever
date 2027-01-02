//
//  LyricsParser.swift
//  SpotlightLyrics
//
//  Created by Scott Rong on 2017/4/2.
//  Copyright © 2017 Scott Rong. All rights reserved.
//

import Foundation

public class LyricsParser {
    
    public var header: LyricsHeader
    var lyrics: [LyricLine] = []
    
    // MARK: Initializers
    
    public init(lyrics: String) {
        header = LyricsHeader()
        commonInit(lyrics: lyrics)
    }
    
    
    private func commonInit(lyrics: String) {
        header = LyricsHeader()
        parse(lyrics: lyrics)
    }
    
    
    // MARK: Privates
    
    private func parse(lyrics: String) {
        let lines = lyrics
            .replacingOccurrences(of: "\\n", with: "\n")
            .trimmingCharacters(in: .quotes)
            .trimmingCharacters(in: .newlines)
            .components(separatedBy: .newlines)
        
        for line in lines {
            parseLine(line: line)
        }
        
        // sort by time
        self.lyrics.sort{ $0.startTimeMS < $1.startTimeMS }
        
        // parse header into lyrics
        // insert header distribute by averge time intervals
//        if self.lyrics.count > 0 {
//            var headers: [String] = []
//            
//            if let title = header.title {
//                headers.append(title)
//            }
//            
//            if let author = header.author {
//                headers.append(author)
//            }
//            if let album = header.album {
//                headers.append(album)
//            }
//            if let by = header.by {
//                headers.append(by)
//            }
//            if let editor = header.editor {
//                headers.append(editor)
//            }
//            
////            let intervalPerHeader = self.lyrics[0].time / TimeInterval(headers.count)
//            
////            var headerLyrics: [LyricsItem] = headers.enumerated().map { LyricsItem(time: intervalPerHeader * TimeInterval($0.offset), text: $0.element) }
////            if (headerLyrics.count > 0) {
////                headerLyrics.append(LyricsItem(time: intervalPerHeader * TimeInterval(headerLyrics.count), text: ""))
////            }
////            
////            self.lyrics.insert(contentsOf: headerLyrics, at: 0)
//        }
        
    }
    
    private func parseLine(line: String) {
        guard let line = line.blankToNil() else {
            return
        }

//        if let title = parseHeader(prefix: "ti", line: line) {
//            header.title = title
//            return
//        }
//        if let author = parseHeader(prefix: "ar", line: line) {
//            header.author = author
//            return
//        }
//        if let album = parseHeader(prefix: "al", line: line) {
//            header.album = album
//            return
//        }
//        if let by = parseHeader(prefix: "by", line: line) {
//            header.by = by
//            return
//        }
        if let offset = parseHeader(prefix: "offset", line: line) {
            if let value = TimeInterval(offset), LyricLine.isValidTimestamp(abs(value)) {
                header.offset = value
            }
            return
        }
        lyrics += parseLyric(line: line)
//        if let editor = parseHeader(prefix: "re", line: line) {
//            header.editor = editor
//            return
//        }
//        if let version = parseHeader(prefix: "ve", line: line) {
//            header.version = version
//            return
//        }
        
    }
    
    private func parseHeader(prefix: String, line: String) -> String? {
        if line.hasPrefix("[" + prefix + ":") && line.hasSuffix("]") {
            let startIndex = line.index(line.startIndex, offsetBy: prefix.count + 2)
            let endIndex = line.index(line.endIndex, offsetBy: -1)
            return String(line[startIndex..<endIndex])
        } else {
            return nil
        }
    }
    
    private func parseLyric(line: String) -> [LyricLine] {
        var words = line
        var startTimes: [TimeInterval] = []
        // A line can open with several time tags, one for each time it's sung
        while words.hasPrefix("["),
              let closure = words.range(of: "]"),
              let startTime = parseTimeTag(words[words.index(after: words.startIndex)..<closure.lowerBound]) {
            startTimes.append(startTime)
            words = words[closure.upperBound...].trimmingCharacters(in: .whitespaces)
        }
        // Skip lines that are nothing but tags
        if words.isEmpty && line.hasSuffix("]") {
            return []
        }
        // [offset:] is in milliseconds, and a positive one shows lyrics sooner
        return startTimes.compactMap {
            let adjusted = max($0 - header.offset, 0)
            guard LyricLine.isValidTimestamp(adjusted) else { return nil }
            return LyricLine(startTime: adjusted, words: words)
        }
    }
    
    /// Milliseconds for the inside of a time tag such as "01:23.45", nil for any other tag.
    private func parseTimeTag(_ tag: Substring) -> TimeInterval? {
        let tag = tag.trimmingCharacters(in: .whitespaces)
        guard tag.first?.isNumber == true, tag.contains(":") else {
            return nil
        }
        var seconds: TimeInterval = 0
        for part in tag.split(separator: ":", omittingEmptySubsequences: false) {
            guard part.allSatisfy({ $0.isNumber || $0 == "." }),
                  let value = TimeInterval(part) else { return nil }
            seconds = seconds * 60 + value
        }
        let milliseconds = seconds * 1000
        return LyricLine.isValidTimestamp(milliseconds) ? milliseconds : nil
    }
}
