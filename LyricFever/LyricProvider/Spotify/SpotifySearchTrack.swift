//
//  SpotifySearchTrack.swift
//  Lyric Fever
//
//  Spotify search results, and picking the one to use automatically.
//

struct SpotifySearchTrack {
    let id: String
    let name: String
    let artists: [String]
    let albumName: String
    let durationMS: Int?
}
