//
//  LRCLIBLyricProvider.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-06-16.
//

import Foundation

class LRCLIBLyricProvider: LyricProvider {
    var providerName = "LRCLIB Lyric Provider"
    // LRCLIB User Agent
    let LRCLIBUserAgentConfig = URLSessionConfiguration.default
    let LRCLIBUserAgentSession: URLSession
    
    init() {
//        LRCLIBUserAgentConfig.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_6_1) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"]
        LRCLIBUserAgentConfig.httpAdditionalHeaders = ["User-Agent": "Lyric Fever v3.3 (https://github.com/aviwad/LyricFever)"]
        LRCLIBUserAgentConfig.applyLyricProviderTimeouts()
        LRCLIBUserAgentSession = URLSession(configuration: LRCLIBUserAgentConfig)
    }
    
    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?, durationMS: Int?) async throws -> NetworkFetchReturn {
        guard let currentlyPlayingArtist, let currentAlbumName else {
            print("artist or album missing")
            return NetworkFetchReturn(lyrics: [])
        }
        let song = PlayingSong(trackName: trackName, artistName: currentlyPlayingArtist,
                               albumName: currentAlbumName, durationMS: durationMS)
        var items = [
            URLQueryItem(name: "artist_name", value: currentlyPlayingArtist),
            URLQueryItem(name: "track_name", value: trackName),
            URLQueryItem(name: "album_name", value: currentAlbumName)
        ]
        if let durationMS, durationMS > 0 {
            items.append(URLQueryItem(name: "duration", value: String(durationMS / 1000)))
        }
        guard let url = makeComponents(path: "/api/get", items: items).url else {
            return NetworkFetchReturn(lyrics: [])
        }
        print("LRCLIB /api/get: \(url.absoluteString)")
        let req = URLRequest(url: url)
        let urlResponseAndData = try await LRCLIBUserAgentSession.data(for: req)
        // LRCLIB answers 404 with a `{"name":"TrackNotFound",...}` body (no `id`), which is just
        // "no lyrics for this track", not a decoding failure.
        let statusCode = (urlResponseAndData.1 as? HTTPURLResponse)?.statusCode
        if statusCode == 404 {
            print("LRCLIB: no lyrics found for this track (404)")
            return NetworkFetchReturn(lyrics: [])
        }
        guard statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let lrcLyrics = try JSONDecoder().decode(LRCLIBLyrics.self, from: urlResponseAndData.0)
        guard song.score(title: lrcLyrics.trackName, artist: lrcLyrics.artistName, album: lrcLyrics.albumName,
                         durationMS: Int(exactly: (lrcLyrics.duration * 1000).rounded())) != nil else {
            return NetworkFetchReturn(lyrics: [])
        }
        return NetworkFetchReturn(lyrics: lrcLyrics.lyrics)
    }
    
    func fetchNetworkLyrics2(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?) async throws -> NetworkFetchReturn {
        let artist = currentlyPlayingArtist?.replacingOccurrences(of: "&", with: "")
        let album = currentAlbumName?.replacingOccurrences(of: "&", with: "")
        let trackName = trackName.replacingOccurrences(of: "&", with: "")
        if let artist = artist, let album = album, let url = URL(string: "https://lrclib.net/api/get?artist_name=\(artist)&track_name=\(trackName)&album_name=\(album)") {
            print("the lrclib call is \(url.absoluteString)")
            let request = URLRequest(url: url)
            let urlResponseAndData = try await LRCLIBUserAgentSession.data(for: request)
            print(String(describing: urlResponseAndData.0))
            let lrcLyrics = try JSONDecoder().decode(LRCLIBLyrics.self, from: urlResponseAndData.0)
            return NetworkFetchReturn(lyrics: lrcLyrics.lyrics)
        }
        return NetworkFetchReturn(lyrics: [])
    }
    
    func search(trackName: String, artistName: String) async throws -> [SongResult] {
        guard let url = makeComponents(path: "/api/search", items: [
            URLQueryItem(name: "track_name", value: trackName),
            URLQueryItem(name: "artist_name", value: artistName)
        ]).url else {
            print("MassSearch: LRCLIB: failed to generate URl")
            return []
        }
        print("LRCLIB /api/search: \(url.absoluteString)")
        let req = URLRequest(url: url)
        print("The request is \(req)")
        let urlResponseAndData = try await LRCLIBUserAgentSession.data(for: req)
        let statusCode = (urlResponseAndData.1 as? HTTPURLResponse)?.statusCode
        if statusCode == 404 {
            return []
        }
        guard statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let lrcLyrics = try JSONDecoder().decode(PluralLRCLIBLyrics.self, from: urlResponseAndData.0)
        print("lrc downloaded")
        var results: [SongResult] = []
        for lyric in lrcLyrics.lyrics {
            print("lrc lyric: \(lyric.name)")
            results.append(SongResult(lyricType: "LRCLIB", songName: lyric.trackName, albumName: lyric.albumName, artistName: lyric.artistName, lyrics: lyric.lyrics))
        }
        return results
    }
    
    func makeComponents(path: String, items: [URLQueryItem]) -> URLComponents {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "lrclib.net"
        comps.path = path
        comps.queryItems = items
        return comps
    }
}
