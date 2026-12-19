//
//  MusicBrainzArtworkService.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//


//
//  MusicBrainz.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-18.
//

import Foundation
import AppKit

class MusicBrainzArtworkService {
    // MusicBrainz rejects clients without an identifying User-Agent (503, which can surface as a TLS
    // abort): https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting
    private static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        return "LyricFever/\(version) ( https://github.com/aviwadhwa2003/LyricFever )"
    }

    static func findMbid(albumName: String, artistName: String) async -> String? {
//        https://musicbrainz.org/ws/2/release/?query=artist:"charli%20xcx"%20AND%20release:"super%20ultra"&fmt=json
        // Quoted, so every word of a name belongs to its field.
        let query = "artist:\(quoted(artistName)) AND release:\(quoted(albumName))"
        // Strict encoding: "&", "+" and "#" in a name must not end up splitting or changing the query
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: allowed),
              let mbidUrl = URL(string: "https://musicbrainz.org/ws/2/release/?query=\(encodedQuery)&fmt=json") else {
            return nil
        }
        var request = URLRequest(url: mbidUrl)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                print("\(#function) MusicBrainz answered \((response as? HTTPURLResponse)?.statusCode ?? -1)")
                return nil
            }
            let releases = try JSONDecoder().decode(MusicBrainzReply.self, from: data).releases
            // The search is fuzzy and always returns *something* (e.g. for a file titled just "track10"),
            // so only accept a release whose title and artist really are the album and artist we asked for.
            guard let release = releases.first(where: { isMatch($0, albumName: albumName, artistName: artistName) }) else {
                print("\(#function) no release matched \"\(albumName)\" by \"\(artistName)\" (\(releases.count) results)")
                return nil
            }
            return release.id
        } catch {
            print("\(#function) failed: \(error)")
            return nil
        }
    }

    /// `name` as a quoted phrase in MusicBrainz's (Lucene) query syntax.
    private static func quoted(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func isMatch(_ release: MusicBrainzReply.MusicBrainzRelease, albumName: String, artistName: String) -> Bool {
        guard let title = release.title, TextSimilarity.namesMatch(title, albumName) else {
            return false
        }
        return release.artistNames.contains { TextSimilarity.namesMatch($0, artistName) }
    }

    static func artworkUrl(_ mbid: String) -> URL? {
        return URL(string:"https://coverartarchive.org/release/\(mbid)/front")
    }
    
    static func artworkImage(for mbid: String) async -> NSImage? {
        guard let artworkUrl = artworkUrl(mbid) else {
            print("\(#function) failed to url")
            return nil
        }
        do {
            let artwork = try await URLSession.shared.data(for: URLRequest(url: artworkUrl))
            return NSImage(data: artwork.0)
        } catch {
            print("\(#function) failed to download artwork \(error)")
            return nil
        }
    }
}
