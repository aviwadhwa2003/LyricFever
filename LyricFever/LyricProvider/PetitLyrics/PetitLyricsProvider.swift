//
//  PetitLyricsProvider.swift
//  Lyric Fever
//
//  PetitLyrics: mostly Japanese, plus some international songs. A single form POST both searches
//  and returns the lyrics. Protocol as used by EeveeSpotify's PetitLyrics source.
//

import Foundation
import StringMetric

class PetitLyricsProvider: LyricProvider {
    var providerName = "PetitLyrics Lyric Provider"

    private func songs(trackName: String, artistName: String, maxCount: Int) async throws -> [PetitSong] {
        var request = URLRequest(url: URL(string: "https://p1.petitlyrics.com/api/GetPetitLyricsData.php")!, timeoutInterval: lyricProviderRequestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [
            ("clientAppId", "p1110417"),
            ("terminalType", "10"),
            ("lyricsType", "3"),
            ("key_title", trackName),
            ("key_artist", artistName),
            ("max_count", "\(maxCount)"),
        ]
        // URLQueryItem leaves "+" and "&" meaningful in a form body, so encode strictly.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        request.httpBody = fields
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return PetitLyricsParser.songs(from: data)
    }

    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?) async throws -> NetworkFetchReturn {
        guard let currentlyPlayingArtist else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        // This is used without the user looking, so both title and artist have to match.
        let match = try await songs(trackName: trackName, artistName: currentlyPlayingArtist, maxCount: 5).first {
            trackName.lowercased().distance(between: $0.title.lowercased()) > 0.75
                && currentlyPlayingArtist.lowercased().distance(between: $0.artist.lowercased()) > 0.75
        }
        return NetworkFetchReturn(lyrics: match?.lyrics ?? [], colorData: nil)
    }

    func search(trackName: String, artistName: String) async throws -> [SongResult] {
        try await songs(trackName: trackName, artistName: artistName, maxCount: 5).map {
            SongResult(lyricType: "PetitLyrics", songName: $0.title, albumName: $0.album, artistName: $0.artist, lyrics: $0.lyrics)
        }
    }
}
