//
//  SpicyLyricsProvider.swift
//  Lyric Fever
//
//  Spicy Lyrics (word-synced community lyrics, with other catalogues behind it) through its public
//  developer API: https://developers.spicylyrics.org.
//
//  DISABLED for now: this app doesn't have API access yet. Until a key is set in `apiKey` below,
//  every fetch and search returns no results without making any network requests.
//

import Foundation

class SpicyLyricsProvider: LyricProvider {
    var providerName = "SpicyLyrics Lyric Provider"

    // TODO: set this once the app has been granted SpicyLyrics API access. While empty the provider is disabled.
    private let apiKey = ""

    /// Nil when the API has nothing for this request (404).
    private func get<Body: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Body? {
        var components = URLComponents(string: "https://api.spicylyrics.org")!
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: lyricProviderRequestTimeout)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("Lyric Fever (https://github.com/aviwad/LyricFever)", forHTTPHeaderField: "User-Agent")

        // 503 means the lyrics are still being prepared, so give it a couple more chances.
        for attempt in 0..<3 {
            if attempt > 0 {
                try await Task.sleep(for: .seconds(2))
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return try JSONDecoder().decode(SpicyLyricsEnvelope<Body>.self, from: data).Body
            case 404: return nil
            case 503: continue
            case 401, 403: throw URLError(.userAuthenticationRequired)
            default: throw URLError(.badServerResponse)
            }
        }
        return nil
    }

    private func searchTracks(trackName: String, artistName: String) async throws -> [SpicyLyricsSearch.Track] {
        let result: SpicyLyricsSearch? = try await get("/v1/tracks/search", query: [
            URLQueryItem(name: "title", value: trackName),
            URLQueryItem(name: "artist", value: artistName),
            URLQueryItem(name: "limit", value: "5"),
        ])
        return result?.results ?? []
    }

    private func lyrics(forTrackID trackID: String) async throws -> [LyricLine] {
        let body: SpicyLyricsBody? = try await get("/v1/lyrics/\(trackID)")
        return body?.lyrics ?? []
    }

    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?, durationMS _: Int?) async throws -> NetworkFetchReturn {
        guard !apiKey.isEmpty else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        var id: String? = trackID
        // Anything that isn't a Spotify track id (e.g. a local file) has to be looked up by name.
        if trackID.range(of: "^[A-Za-z0-9]{22}$", options: .regularExpression) == nil {
            guard let currentlyPlayingArtist else {
                return NetworkFetchReturn(lyrics: [], colorData: nil)
            }
            id = try await searchTracks(trackName: trackName, artistName: currentlyPlayingArtist).first { $0.tier == "exact" }?.id
        }
        guard let id else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        return NetworkFetchReturn(lyrics: try await lyrics(forTrackID: id), colorData: nil)
    }

    /// The album is ignored: this provider is searched by title and artist only.
    func search(trackName: String, artistName: String, albumName _: String) async throws -> [SongResult] {
        guard !apiKey.isEmpty else { return [] }
        var results: [SongResult] = []
        // Few results: each one costs a request against the user's rate limit.
        for track in try await searchTracks(trackName: trackName, artistName: artistName).prefix(3) {
            guard let lyrics = try? await lyrics(forTrackID: track.id), !lyrics.isEmpty else { continue }
            results.append(SongResult(lyricType: "SpicyLyrics", songName: track.title, albumName: track.album ?? "", artistName: track.artists.joined(separator: ", "), lyrics: lyrics))
        }
        return results
    }
}
