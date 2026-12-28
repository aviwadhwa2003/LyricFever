//
//  KugouLyricProvider.swift
//  Lyric Fever
//
//  Kugou fallback lyric source — plain HTTP/JSON with no auth or request signing (unlike
//  NetEase's eapi scheme), just a three-step search -> candidates -> download flow, plus
//  decrypting the downloaded KRC content (see KugouKrcDecoder.swift). Ported from
//  MxIris-LyricsX-Project/LyricsKit (https://github.com/MxIris-LyricsX-Project/LyricsKit).
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation
import StringMetric

class KugouLyricProvider: LyricProvider {
    var providerName = "Kugou Lyric Provider"
    let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"]
        config.applyLyricProviderTimeouts()
        session = URLSession(configuration: config)
    }

    private func search(term: String) async throws -> KugouSearchResult {
        // Stays http:// — mobilecdn.kugou.com serves a *.cdn.myqcloud.com certificate that
        // doesn't match its own hostname, so https:// fails TLS verification outright (unlike
        // krcs.kugou.com/lyrics.kugou.com below, which do have valid certs). Allowed via a
        // narrowly-scoped ATS exception for just this host in Info.plist.
        var components = URLComponents(string: "http://mobilecdn.kugou.com/api/v3/search/song")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: term),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: "10"),
            URLQueryItem(name: "showtype", value: "1"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(KugouSearchResult.self, from: data)
    }

    private func candidates(hash: String, albumAudioID: Int) async throws -> KugouSearchCandidates {
        var components = URLComponents(string: "https://krcs.kugou.com/search")!
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: ""),
            URLQueryItem(name: "duration", value: ""),
            URLQueryItem(name: "hash", value: hash),
            URLQueryItem(name: "album_audio_id", value: "\(albumAudioID)"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(KugouSearchCandidates.self, from: data)
    }

    private func downloadLyrics(candidate: KugouSearchCandidates.Candidate) async throws -> [LyricLine] {
        var components = URLComponents(string: "https://lyrics.kugou.com/download")!
        components.queryItems = [
            URLQueryItem(name: "id", value: candidate.id),
            URLQueryItem(name: "accesskey", value: candidate.accesskey),
            URLQueryItem(name: "fmt", value: "krc"),
            URLQueryItem(name: "charset", value: "utf8"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "ver", value: "1"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, _) = try await session.data(from: url)
        let response = try JSONDecoder().decode(KugouLyricsResponse.self, from: data)
        guard let krcText = KugouKrcDecoder.decryptToLRCLikeText(response.content) else {
            return []
        }
        return KugouKrcDecoder.parseLyricLines(from: krcText)
    }

    // First matching candidate whose song/singer name is a reasonable match for what's
    // actually playing — Kugou's search step alone doesn't return a song/artist name to
    // check against (only a content hash), so the similarity check happens one step later,
    // against the richer candidate metadata.
    private func bestCandidate(for infos: [KugouSearchResult.Info], trackName: String, artistName: String?) async -> KugouSearchCandidates.Candidate? {
        for info in infos {
            guard let candidatesResponse = try? await candidates(hash: info.hash, albumAudioID: info.albumAudioID),
                  let candidate = candidatesResponse.candidates.first else { continue }
            if let artistName {
                let conditions = [
                    trackName.distance(between: candidate.song) > 0.75,
                    artistName.distance(between: candidate.singer) > 0.75,
                ]
                guard conditions.filter({ $0 }).count >= 1 else { continue }
            }
            return candidate
        }
        return nil
    }

    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?) async throws -> NetworkFetchReturn {
        guard let currentlyPlayingArtist else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        let result = try await search(term: "\(trackName) \(currentlyPlayingArtist)")
        guard let candidate = await bestCandidate(for: result.data.info, trackName: trackName, artistName: currentlyPlayingArtist) else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        let lyrics = try await downloadLyrics(candidate: candidate)
        if lyrics.isInstrumentalPlaceholder {
            let isSameSong = isSameTitleAndArtist(trackName, currentlyPlayingArtist, as: candidate.song, by: candidate.singer)
            return NetworkFetchReturn(lyrics: [], colorData: nil, isInstrumental: isSameSong)
        }
        return NetworkFetchReturn(lyrics: lyrics, colorData: nil)
    }

    func search(trackName: String, artistName: String, albumName: String) async throws -> [SongResult] {
        let result = try await search(term: [trackName, artistName, albumName].filter { !$0.isEmpty }.joined(separator: " "))
        var results: [SongResult] = []
        for info in result.data.info.prefix(5) {
            guard let candidatesResponse = try? await candidates(hash: info.hash, albumAudioID: info.albumAudioID),
                  let candidate = candidatesResponse.candidates.first else { continue }
            guard let lyrics = try? await downloadLyrics(candidate: candidate), !lyrics.isEmpty else { continue }
            results.append(SongResult(lyricType: "Kugou", songName: candidate.song, albumName: info.albumName ?? "", artistName: candidate.singer, lyrics: lyrics, durationMS: candidate.duration))
        }
        return results
    }
}
