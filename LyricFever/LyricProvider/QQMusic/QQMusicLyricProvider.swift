//
//  QQMusicLyricProvider.swift
//  Lyric Fever
//
//  QQ Music fallback lyric source. Search hits client_search_cp (plain GET JSON, no auth), and lyrics
//  come from lyric_download.fcg as a small XML
//  envelope wrapping a hex/3DES/zlib-encrypted "QRC" blob — see QQMusicQrcDecoder.swift and
//  QQMusicDES.swift. Ported from MxIris-LyricsX-Project/LyricsKit
//  (https://github.com/MxIris-LyricsX-Project/LyricsKit), adapted to this codebase's plain
//  URLSession networking and existing similarity-matching pattern (see KugouLyricProvider).
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation

class QQMusicLyricProvider: LyricProvider {
    var providerName = "QQMusic Lyric Provider"
    let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"]
        config.applyLyricProviderTimeouts()
        session = URLSession(configuration: config)
    }

    /// QQ Music's suggestions (smartbox_new.fcg) return nothing for most titles. LyricsX also asks
    /// musicu.fcg, which fails with code 2001 more often than not.
    private func search(term: String) async throws -> [QQMusicSearchResponse.Song] {
        var components = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")!
        components.queryItems = [
            URLQueryItem(name: "w", value: term),
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "n", value: "5"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

        let (data, _) = try await session.data(for: request)
        let result = try JSONDecoder().decode(QQMusicSearchResponse.self, from: data)
        guard result.code == 0 else { return [] }
        return result.data.song.list
    }

    private func fetchLyricsXML(musicID: Int) async throws -> String {
        let formBody = "musicid=\(musicID)&version=15&miniversion=82&lrctype=4"
        guard let bodyData = formBody.data(using: .utf8) else {
            throw URLError(.cannotParseResponse)
        }
        var request = URLRequest(url: URL(string: "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("https://c.y.qq.com/", forHTTPHeaderField: "Referer")
        request.httpBody = bodyData

        let (data, _) = try await session.data(for: request)
        guard let text = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        // The response sometimes wraps its payload in an XML comment.
        return text
            .replacingOccurrences(of: "<!--", with: "")
            .replacingOccurrences(of: "-->", with: "")
    }

    private func lyricLines(forMusicID musicID: Int) async throws -> [LyricLine] {
        let xml = try await fetchLyricsXML(musicID: musicID)
        guard let hex = QQMusicQrcDecoder.extractTagText("content", from: xml),
              let decrypted = QQMusicQrcDecoder.decrypt(hex: hex) else {
            return []
        }
        return QQMusicQrcDecoder.parseLyricLines(from: decrypted)
    }

    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?) async throws -> NetworkFetchReturn {
        guard let currentlyPlayingArtist else {
            return NetworkFetchReturn(lyrics: [])
        }
        let query = SearchRanking.Query(trackName: trackName, artistName: currentlyPlayingArtist, albumName: currentAlbumName ?? "")
        let songs = try await search(term: "\(trackName) \(currentlyPlayingArtist)")
        let listed = songs.map { (musicID: $0.songid, result: songResult($0, lyrics: [])) }
        let musicIDs = Dictionary(uniqueKeysWithValues: listed.map { ($0.result.id, $0.musicID) })
        // The search also returns other songs by the artist, so take the best match only if it is close.
        // 0.75 lets through the right title with the artist written in another script.
        for result in SearchRanking.sorted(listed.map(\.result), for: query, prioritizeWordSync: false) {
            guard SearchRanking.score(result, for: query) >= 0.75, let musicID = musicIDs[result.id],
                  let lyrics = try? await lyricLines(forMusicID: musicID), !lyrics.isEmpty else { continue }
            return NetworkFetchReturn(lyrics: lyrics)
        }
        return NetworkFetchReturn(lyrics: [])
    }

    private func songResult(_ song: QQMusicSearchResponse.Song, lyrics: [LyricLine]) -> SongResult {
        SongResult(lyricType: "QQMusic", songName: song.songname, albumName: song.albumname, artistName: song.singer.map(\.name).joined(separator: ", "), lyrics: lyrics, durationMS: song.interval * 1000)
    }

    func search(trackName: String, artistName: String) async throws -> [SongResult] {
        let songs = try await search(term: "\(trackName) \(artistName)")
        var results: [SongResult] = []
        for song in songs.prefix(5) {
            guard let lyrics = try? await lyricLines(forMusicID: song.songid), !lyrics.isEmpty else { continue }
            results.append(songResult(song, lyrics: lyrics))
        }
        return results
    }
}
