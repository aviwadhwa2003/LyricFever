//
//  PetitLyricsParser.swift
//  Lyric Fever
//
//  PetitLyrics answers in XML. A song's <lyricsData> is base64; for lyricsType 3 it holds a second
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

enum PetitLyricsParser {
    /// Songs from a search response, keeping only those that came with word-synced lyrics.
    /// (Type 1 is untimed text; type 2 is an obfuscated binary format we don't decode.)
    static func songs(from data: Data) -> [PetitSong] {
        guard let root = XMLNode.parse(data) else { return [] }
        return (root.child("songs")?.children(named: "song") ?? []).compactMap { song in
            guard song.text(of: "lyricsType") == "3",
                  let lyricsData = Data(base64Encoded: song.text(of: "lyricsData"), options: .ignoreUnknownCharacters) else {
                return nil
            }
            let lyrics = lines(from: lyricsData)
            guard !lyrics.isEmpty else { return nil }
            return PetitSong(title: song.text(of: "title"), artist: song.text(of: "artist"), album: song.text(of: "album"), lyrics: lyrics)
        }
    }

    static func lines(from data: Data) -> [LyricLine] {
        guard let root = XMLNode.parse(data) else { return [] }
        return root.children(named: "line").compactMap { line in
            let words: [LyricWord] = line.children(named: "word").compactMap { word in
                guard let start = TimeInterval(word.text(of: "starttime")),
                      let end = TimeInterval(word.text(of: "endtime")),
                      LyricLine.isValidTimestamp(start), LyricLine.isValidTimestamp(end) else { return nil }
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
