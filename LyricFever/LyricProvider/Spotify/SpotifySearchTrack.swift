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

extension [SpotifySearchTrack] {
    /// Spotify's first result that is as long as the track being played, within 2 seconds.
    /// Names aren't compared, since the services can write them differently (e.g. romanised or original script).
    /// With no length to compare, Spotify's ranking is all there is.
    func firstMatch(durationMS: Int?) -> SpotifySearchTrack? {
        guard let durationMS else {
            return first
        }
        return first { track in
            guard let trackDuration = track.durationMS else {
                return true
            }
            return abs(durationMS - trackDuration) <= 2000
        }
    }
}
