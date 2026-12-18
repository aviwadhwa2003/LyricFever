//
//  SpotifySearchTrack.swift
//  Lyric Fever
//
//  Spotify search results, and picking the one that really is the track we asked for.
//

import Foundation

struct SpotifySearchTrack {
    let id: String
    let name: String
    let artists: [String]
    let albumName: String
    let durationMS: Int?
}

enum SpotifyTrackMatcher {
    /// The title without "(feat. X)", "[Remastered]", "- Radio Edit" and the like, which the two services write differently.
    static func baseTitle(_ title: String) -> String {
        let stripped = title
            .replacingOccurrences(of: #"\s*[\(\[（【].*?[\)\]）】]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+(feat\.|ft\.).*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty ? title : stripped
    }

    /// Guests named in the title: "(feat. X)", "(with X)", "ft. X", or "+ X" when X is one of `artists`.
    /// The services disagree on whether these belong in the title or only in the artist list.
    static func featured(in title: String, artists: [String] = []) -> [String] {
        let pattern = #/(?i)(?:[\(\[（【]\s*(?:feat\.?|ft\.?|featuring|with)|\s(?:feat\.|ft\.))\s+([^\(\)\[\]（）【】]+)/#
        var names = title.matches(of: pattern).map { String($0.1).trimmingCharacters(in: .whitespaces) }
        if let plus = plusGuest(in: title, artists: artists) {
            names.append(plus.name)
        }
        return names
    }

    // "+" is also part of ordinary titles, so it only counts when followed by an artist of the track
    private static func plusGuest(in title: String, artists: [String]) -> (name: String, range: Range<String.Index>)? {
        guard let match = title.firstMatch(of: #/\s+\+\s+([^\(\[]+)/#) else {
            return nil
        }
        let name = String(match.1).trimmingCharacters(in: .whitespaces)
        guard artists.contains(where: { TextSimilarity.namesMatch(folded($0), folded(name)) }) else {
            return nil
        }
        return (name, match.range)
    }

    private static func comparableTitle(_ title: String, artists: [String]) -> String {
        var title = title
        if let plus = plusGuest(in: title, artists: artists) {
            title.removeSubrange(plus.range)
        }
        return folded(baseTitle(title))
    }

    /// Whether every guest of the requested title is on the track, so a solo version isn't taken for a duet
    private static func hasFeatured(_ track: SpotifySearchTrack, _ title: String) -> Bool {
        featured(in: title, artists: track.artists).allSatisfy { guest in
            folded(track.name).contains(folded(guest))
                || track.artists.contains { TextSimilarity.namesMatch(folded($0), folded(guest)) }
        }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    // No substring matching for titles: "Go" must not match "Gold"
    static func titleMatches(_ track: SpotifySearchTrack, _ title: String) -> Bool {
        TextSimilarity.editSimilarity(comparableTitle(track.name, artists: track.artists),
                                      comparableTitle(title, artists: track.artists)) >= 0.8
    }

    static func artistMatches(_ track: SpotifySearchTrack, _ artist: String) -> Bool {
        track.artists.contains { TextSimilarity.namesMatch(folded($0), folded(artist)) }
    }

    /// The results that are plausibly the requested track, best first.
    /// Guests named in the requested title must be on the track.
    /// Title and artist must both match. When the duration is known and agrees, one of the two is enough,
    /// since the services can disagree on the script (romanised or original) of the other.
    static func matches(in tracks: [SpotifySearchTrack], title: String, artist: String, durationMS: Int? = nil) -> [SpotifySearchTrack] {
        let scored: [(track: SpotifySearchTrack, score: Int)] = tracks.compactMap { track in
            guard hasFeatured(track, title) else {
                return nil
            }
            let titleMatch = titleMatches(track, title)
            let artistMatch = artistMatches(track, artist)
            var sameDuration = false
            if let durationMS, let trackDuration = track.durationMS {
                sameDuration = abs(durationMS - trackDuration) <= 2000
            }
            guard (titleMatch && artistMatch) || (sameDuration && (titleMatch || artistMatch)) else {
                return nil
            }
            let exactTitle = folded(track.name) == folded(title)
            // A guest we didn't ask for is probably another version
            let extraGuest = !featured(in: track.name, artists: track.artists).allSatisfy {
                folded("\(title) \(artist)").contains(folded($0))
            }
            let score = (titleMatch ? 4 : 0) + (artistMatch ? 4 : 0) + (sameDuration ? 2 : 0) + (exactTitle ? 1 : 0) - (extraGuest ? 3 : 0)
            return (track, score)
        }
        // Equal scores keep Spotify's own relevance order
        return scored.enumerated()
            .sorted { ($0.element.score, $1.offset) > ($1.element.score, $0.offset) }
            .map { $0.element.track }
    }
}
