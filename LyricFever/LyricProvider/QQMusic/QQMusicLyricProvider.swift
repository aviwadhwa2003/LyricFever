//
//  QQMusicLyricProvider.swift
//  Lyric Fever
//
//  QQ Music fallback lyric source. Search hits QQ Music's musicu.fcg "DoSearchForQQMusicDesktop"
//  endpoint (plain POST JSON, no auth), and lyrics come from lyric_download.fcg as a small XML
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
import StringMetric

class QQMusicLyricProvider: LyricProvider {
    var providerName = "QQMusic Lyric Provider"
    let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"]
        config.applyLyricProviderTimeouts()
        session = URLSession(configuration: config)
    }

    private func search(term: String) async throws -> [QQMusicSongItem] {
        var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")!
        components.queryItems = [
            URLQueryItem(name: "key", value: term),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

        let (data, _) = try await session.data(for: request)
        let result = try JSONDecoder().decode(QQMusicSearchResponse.self, from: data)
        guard result.code == 0 else { return [] }
        return result.data.song.itemlist
    }

    private func songDetail(forMusicID musicID: Int) async throws -> QQMusicSongDetailResponse.Song? {
        let url = URL(string: "https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?songid=\(musicID)&format=json")!
        var request = URLRequest(url: url)
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: request)
        return try JSONDecoder().decode(QQMusicSongDetailResponse.self, from: data).data.first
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
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        let candidates = try await search(term: "\(trackName) \(currentlyPlayingArtist)")
        // Check every candidate in order rather than giving up after the first one fails to
        // match, matching the pattern already used by KugouLyricProvider/NetEaseLyricProvider.
        for item in candidates {
            guard let musicID = Int(item.id) else { continue }
            let conditions = [
                trackName.distance(between: item.name) > 0.75,
                currentlyPlayingArtist.distance(between: item.singer) > 0.75,
            ]
            guard conditions.filter({ $0 }).count >= 1 else { continue }
            guard let lyrics = try? await lyricLines(forMusicID: musicID), !lyrics.isEmpty else { continue }
            if lyrics.isInstrumentalPlaceholder {
                if isSameTitleAndArtist(trackName, currentlyPlayingArtist, as: item.name, by: item.singer) {
                    return NetworkFetchReturn(lyrics: [], colorData: nil, isInstrumental: true)
                }
                continue
            }
            return NetworkFetchReturn(lyrics: lyrics, colorData: nil)
        }
        return NetworkFetchReturn(lyrics: [], colorData: nil)
    }

    func search(trackName: String, artistName: String, albumName: String) async throws -> [SongResult] {
        let candidates = try await search(term: [trackName, artistName, albumName].filter { !$0.isEmpty }.joined(separator: " "))
        var results: [SongResult] = []
        for item in candidates.prefix(5) {
            guard let musicID = Int(item.id) else { continue }
            guard let lyrics = try? await lyricLines(forMusicID: musicID), !lyrics.isEmpty else { continue }
            // Missing details must not cost us the result.
            let detail = try? await songDetail(forMusicID: musicID)
            results.append(SongResult(lyricType: "QQMusic", songName: item.name, albumName: detail?.album.name ?? "", artistName: item.singer, lyrics: lyrics, durationMS: detail?.interval.map { $0 * 1000 }))
        }
        return results
    }
}
