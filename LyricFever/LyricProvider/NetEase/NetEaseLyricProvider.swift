//
//  NetEaseLyricsProvider.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-06-16.
//
//  Previously routed through a third-party proxy (neteasecloudmusicapi-ten-wine.vercel.app)
//  that has since gone down. Rewritten to hit NetEase's own endpoints directly — search is
//  plain HTTP with a 2-request cookie-capture dance, but the lyrics endpoint requires
//  NetEase's "eapi" request-signing scheme (see NetEaseEapiClient.swift). Ported from
//  MxIris-LyricsX-Project/LyricsKit (https://github.com/MxIris-LyricsX-Project/LyricsKit),
//  adapted to this codebase's plain URLSession networking and existing NetEaseSearch/
//  NetEaseLyrics response models (which already matched LyricsKit's shape almost exactly,
//  since both ultimately describe NetEase's own JSON).
//

import Foundation
import StringMetric

class NetEaseLyricProvider: LyricProvider {
    var providerName = "NetEase Lyric Provider"
    let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"]
        config.applyLyricProviderTimeouts()
        session = URLSession(configuration: config)
    }

    // Real NetEase search: POST music.163.com/api/search/pc. The first request's response
    // carries a Set-Cookie header that the second (otherwise identical) request must send
    // back as Cookie for the search to succeed — matching LyricsKit's approach.
    private func performSearch(term: String, limit: Int) async throws -> NetEaseSearch {
        var components = URLComponents(string: "https://music.163.com/api/search/pc")!
        components.queryItems = [
            URLQueryItem(name: "s", value: term),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "type", value: "1"),
        ]
        guard let url = components.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        let (_, firstResponse) = try await session.data(for: request)
        if let httpResponse = firstResponse as? HTTPURLResponse,
           let setCookie = httpResponse.value(forHTTPHeaderField: "Set-Cookie"),
           let cookieIdx = setCookie.firstIndex(of: ";") {
            request.setValue(String(setCookie[..<cookieIdx]), forHTTPHeaderField: "Cookie")
        }

        let (data, _) = try await session.data(for: request)
        return try JSONDecoder().decode(NetEaseSearch.self, from: data)
    }

    private func fetchLyrics(trackID: Int) async throws -> NetEaseLyrics {
        let payload: [String: String] = [
            "id": "\(trackID)",
            "cp": "false",
            "lv": "0",
            "kv": "0",
            "tv": "0",
            "rv": "0",
            "yv": "0",
            "ytv": "0",
            "yrv": "0",
            "csrf_token": "",
        ]
        let raw = try await NetEaseEapiClient.post(
            url: "https://interface3.music.163.com/eapi/song/lyric/v1",
            payload: payload,
            session: session
        )
        return try JSONDecoder().decode(NetEaseLyrics.self, from: raw)
    }

    /// Prefers NetEase's word-timed yrc when it has one, otherwise falls back to the plain lrc.
    private func lyricLines(from neteaseLyrics: NetEaseLyrics) -> [LyricLine] {
        if let yrc = neteaseLyrics.yrc?.lyric {
            let wordSynced = NetEaseYrcParser.parseLyricLines(from: yrc)
            if !wordSynced.isEmpty {
                print("NetEase: using word-synced YRC lyrics (\(wordSynced.count) lines)")
                return wordSynced
            }
        }
        print("NetEase: no usable YRC, falling back to line-synced LRC")
        guard let lrc = neteaseLyrics.lrc?.lyric else { return [] }
        return parsedLyricLines(from: lrc)
    }

    private func parsedLyricLines(from lrcText: String) -> [LyricLine] {
        let cleaned = unescapeHTMLEntities(in: lrcText)
        let fixed = fixNetEaseMalformedTimeTags(in: cleaned)
        return LyricsParser(lyrics: fixed).lyrics
    }

    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?) async throws -> NetworkFetchReturn {
        guard let currentlyPlayingArtist, let currentAlbumName else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        let neteasesearch = try await performSearch(term: "\(trackName) \(currentlyPlayingArtist)", limit: 5)
        // The best match isn't always the top search hit (e.g. for covers/remixes), so check
        // every candidate in order rather than giving up after the first one fails to match —
        // matching how the Kugou provider's bestCandidate already behaves.
        for rawNeteaseResult in neteasesearch.result.songs {
            guard let rawNeteaseArtist = rawNeteaseResult.artists.first else { continue }
            // NetEase's search endpoint (unlike the eapi lyrics endpoint) HTML-entity-encodes
            // non-ASCII text in name fields, so these need unescaping before they're fit for
            // similarity comparison or display.
            let neteaseName = unescapeHTMLEntities(in: rawNeteaseResult.name)
            let neteaseArtistName = unescapeHTMLEntities(in: rawNeteaseArtist.name)
            let neteaseAlbumName = unescapeHTMLEntities(in: rawNeteaseResult.album.name)

            let conditions = [
                trackName.distance(between: neteaseName) > 0.75,
                currentlyPlayingArtist.distance(between: neteaseArtistName) > 0.75,
                currentAlbumName.distance(between: neteaseAlbumName) > 0.75,
            ]
            let trueCount = conditions.filter { $0 }.count
            print("Similarity index: for track \(trackName) and netease reply \(neteaseName) is \(trackName.distance(between: neteaseName))")
            print("Similarity index: for album \(currentAlbumName) and netease reply \(neteaseAlbumName) is \(currentAlbumName.distance(between: neteaseAlbumName))")
            print("Similarity index: for artist \(currentlyPlayingArtist) and netease reply \(neteaseArtistName) is \(currentlyPlayingArtist.distance(between: neteaseArtistName))")
            // I need at least 2 conditions to be met: track name, or album, or artist name, match 75% of the way
            guard trueCount >= 2 else {
                print("similarity conditions passed for NetEase: \(trueCount) is less than 2, therefore skipping this NetEase candidate.")
                continue
            }

            guard let neteaseLyrics = try? await fetchLyrics(trackID: rawNeteaseResult.id) else {
                continue
            }

            let lyrics = lyricLines(from: neteaseLyrics)
            if neteaseLyrics.pureMusic == true || lyrics.isInstrumentalPlaceholder {
                if isSameTitleAndArtist(trackName, currentlyPlayingArtist, as: neteaseName, by: neteaseArtistName) {
                    return NetworkFetchReturn(lyrics: [], colorData: nil, isInstrumental: true)
                }
                continue
            }
            // NetEase incorrectly advertises lyrics for EVERY song when it only has the name, artist, composer at 0.0 *sigh*
            if lyrics.isEmpty || lyrics.last?.startTimeMS == 0.0 {
                continue
            }
            return NetworkFetchReturn(lyrics: lyrics, colorData: nil)
        }
        return NetworkFetchReturn(lyrics: [], colorData: nil)
    }
}

// MARK: - Malformed time tag fix
// NetEase occasionally emits time tags with a colon instead of a period before the
// milliseconds, e.g. "[01:23:456]" instead of "[01:23.456]". LyricsParser splits on ":",
// so an unfixed tag like that is misread as 1 hour, 23 minutes, 456 seconds rather than
// 1 minute 23.456 seconds. Matches LyricsKit's own NetEase time-tag fixer.
private let netEaseTimeTagFixerRegex = try! NSRegularExpression(pattern: #"(\[\d+:\d+):(\d+\])"#)

private func fixNetEaseMalformedTimeTags(in text: String) -> String {
    let fullRange = NSRange(text.startIndex..., in: text)
    return netEaseTimeTagFixerRegex.stringByReplacingMatches(in: text, range: fullRange, withTemplate: "$1.$2")
}

// MARK: - HTML entity unescape
// NetEase's legacy search endpoint HTML-entity-encodes non-ASCII text wholesale (CJK
// included, as numeric character references), not just XML-unsafe characters — so this
// needs to decode arbitrary &#NNNN;/&#xHHHH; references, not just a fixed set.
private let numericEntityRegex = try! NSRegularExpression(pattern: #"&#(x[0-9A-Fa-f]+|\d+);"#)

private func unescapeHTMLEntities(in text: String) -> String {
    var s = text
    // Common named entities
    s = s.replacingOccurrences(of: "&apos;", with: "'")
    s = s.replacingOccurrences(of: "&quot;", with: "\"")
    s = s.replacingOccurrences(of: "&amp;", with: "&")
    s = s.replacingOccurrences(of: "&lt;", with: "<")
    s = s.replacingOccurrences(of: "&gt;", with: ">")

    let fullRange = NSRange(s.startIndex..., in: s)
    let matches = numericEntityRegex.matches(in: s, range: fullRange)
    for match in matches.reversed() {
        guard let matchRange = Range(match.range, in: s),
              let codeRange = Range(match.range(at: 1), in: s) else { continue }
        let code = String(s[codeRange])
        let scalarValue: UInt32?
        if code.hasPrefix("x") || code.hasPrefix("X") {
            scalarValue = UInt32(code.dropFirst(), radix: 16)
        } else {
            scalarValue = UInt32(code)
        }
        guard let scalarValue, let scalar = Unicode.Scalar(scalarValue) else { continue }
        s.replaceSubrange(matchRange, with: String(scalar))
    }

    // Normalize stray backslashes that sometimes trail lines from API payloads
    // Keep escaped newlines for LyricsParser to convert, but remove trailing backslashes.
    s = s.replacingOccurrences(of: "\\\n", with: "\n")
    // If payload includes escaped newline markers already, LyricsParser handles "\\n" -> "\n".
    return s
}

// MARK: - Manual multi-result search
extension NetEaseLyricProvider {
    func search(trackName: String, artistName: String, albumName: String) async throws -> [SongResult] {
        let neteasesearch = try await performSearch(term: [trackName, artistName, albumName].filter { !$0.isEmpty }.joined(separator: " "), limit: 5)

        var results: [SongResult] = []
        for song in neteasesearch.result.songs {
            guard let firstArtist = song.artists.first else { continue }
            do {
                let neteaseLyrics = try await fetchLyrics(trackID: song.id)
                let parsed = lyricLines(from: neteaseLyrics)
                if parsed.isEmpty || parsed.last?.startTimeMS == 0.0 { continue }
                results.append(SongResult(lyricType: "NetEase", songName: unescapeHTMLEntities(in: song.name), albumName: unescapeHTMLEntities(in: song.album.name), artistName: unescapeHTMLEntities(in: firstArtist.name), lyrics: parsed, durationMS: song.duration))
            } catch {
                // ignore per-item failure
            }
        }
        return results
    }
}
