//
//  PetitLyricsParser.swift
//  Lyric Fever
//
//  PetitLyrics answers in XML, with each song's <lyricsData> in base64. What it holds depends on
//  <lyricsType>: 1 is plain text; 2 is a binary sheet of line start times with no text; 3 is a second
//  XML document with per-word timings (<line><linestring/><word><starttime/><endtime/><wordstring/>).
//  XMLParser rather than XMLDocument, which doesn't exist on tvOS.
//

import Foundation

struct PetitSong {
    let title: String
    let artist: String
    let album: String
    let lyrics: [LyricLine]
}

/// One <song> of a response, with its lyrics still encoded.
struct PetitEntry {
    let lyricsID: String
    let title: String
    let artist: String
    let album: String
    let lyricsType: String
    let lyricsData: Data
}

enum PetitLyricsParser {
    static func entries(from data: Data) -> [PetitEntry] {
        guard let root = XMLNode.parse(data) else { return [] }
        return (root.child("songs")?.children(named: "song") ?? []).compactMap { song in
            guard let lyricsData = Data(base64Encoded: song.text(of: "lyricsData"), options: .ignoreUnknownCharacters) else {
                return nil
            }
            return PetitEntry(lyricsID: song.text(of: "lyricsId"), title: song.text(of: "title"), artist: song.text(of: "artist"),
                              album: song.text(of: "album"), lyricsType: song.text(of: "lyricsType"), lyricsData: lyricsData)
        }
    }

    /// The entries that have synced lyrics. A type 2 entry takes its text from the type 1 entry
    /// with the same lyrics ID in `textEntries`.
    static func songs(from entries: [PetitEntry], textEntries: [PetitEntry]) -> [PetitSong] {
        entries.compactMap { entry in
            let lyrics: [LyricLine]
            switch entry.lyricsType {
            case "2":
                guard let text = textEntries.first(where: { $0.lyricsType == "1" && $0.lyricsID == entry.lyricsID }),
                      let starts = lineStartTimes(from: entry.lyricsData) else { return nil }
                lyrics = lines(text: String(decoding: text.lyricsData, as: UTF8.self), startTimes: starts)
            case "3":
                lyrics = lines(from: entry.lyricsData)
            default:
                return nil
            }
            guard !lyrics.isEmpty else { return nil }
            return PetitSong(title: entry.title, artist: entry.artist, album: entry.album, lyrics: lyrics)
        }
    }

    /// Line start times in milliseconds from a type 2 sheet: a "MHDROBJT" header, then one 16-bit
    /// count of centiseconds per line, XORed with a key from the header.
    /// Layout as decoded by Lyra (github.com/mhaibaraai/Lyra, MIT).
    static func lineStartTimes(from data: Data) -> [TimeInterval]? {
        let bytes = [UInt8](data)
        let timesOffset = 0xCC
        func uint16(_ offset: Int) -> UInt16 { UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8 }

        guard bytes.count >= timesOffset,
              bytes[0..<8].elementsEqual("MHDROBJT".utf8),
              bytes[0x2C..<0x34].elementsEqual("MLRCOBJT".utf8) else { return nil }
        let count = Int(uint16(0x38)) | Int(uint16(0x3A)) << 16
        guard count > 0, count <= 10_000, bytes.count >= timesOffset + count * 2 else { return nil }

        var key = uint16(0x1A)
        if bytes[0x19] != 0 {
            // The header asks for adjacent bit pairs of the key to be swapped, except the top two.
            key = (key & 0xC003)
                | (key & 0x0C0C) << 2 | (key & 0x3030) >> 2
                | (key & 0x00C0) << 2 | (key & 0x0300) >> 2
        }

        // The 16-bit counter wraps after about 11 minutes; lines are in order, so a drop means a wrap.
        var wraps = 0
        var previous: UInt16 = 0
        return (0..<count).map { index in
            let value = uint16(timesOffset + index * 2) ^ key
            if value < previous { wraps += 1 }
            previous = value
            return TimeInterval((Int(value) + wraps * 0x10000) * 10)
        }
    }

    /// Pairs each line of text with its start time, or returns nothing if the counts don't match.
    static func lines(text: String, startTimes: [TimeInterval]) -> [LyricLine] {
        var rows = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        while rows.count > startTimes.count, rows.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            rows.removeLast()
        }
        guard rows.count == startTimes.count else { return [] }
        return zip(startTimes, rows).map { LyricLine(startTime: $0, words: $1.trimmingCharacters(in: .whitespaces)) }
    }

    static func lines(from data: Data) -> [LyricLine] {
        guard let root = XMLNode.parse(data) else { return [] }
        return root.children(named: "line").compactMap { line in
            let words: [LyricWord] = line.children(named: "word").compactMap { word in
                guard let start = TimeInterval(word.text(of: "starttime")),
                      let end = TimeInterval(word.text(of: "endtime")) else { return nil }
                return LyricWord(text: word.text(of: "wordstring"), startTimeMS: start, durationMS: max(end - start, 0))
            }
            // Blank lines carry no words, so there's no time to place them at.
            guard let first = words.first else { return nil }
            return LyricLine(startTime: first.startTimeMS, words: line.text(of: "linestring"), wordTimings: words)
        }
    }
}

private final class XMLNode {
    let name: String
    var value = ""
    var children: [XMLNode] = []

    init(name: String) {
        self.name = name
    }

    func child(_ name: String) -> XMLNode? { children.first { $0.name == name } }
    func children(named name: String) -> [XMLNode] { children.filter { $0.name == name } }
    // Untrimmed on purpose: a word's trailing space is what separates it from the next one.
    func text(of name: String) -> String { child(name)?.value ?? "" }

    static func parse(_ data: Data) -> XMLNode? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse() else { return nil }
        return builder.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XMLNode?
        private var stack: [XMLNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let node = XMLNode(name: elementName)
            stack.last?.children.append(node)
            if root == nil { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.value += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            _ = stack.popLast()
        }
    }
}
