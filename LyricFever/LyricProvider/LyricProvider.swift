//
//  LyricProvider.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-25.
//

import Foundation

/// Every lyric provider request gives up after this many seconds, so one unreachable provider
/// (e.g. a region-blocked host) can't stall the fetch chain or a manual search for a minute.
let lyricProviderRequestTimeout: TimeInterval = 10

extension URLSessionConfiguration {
    func applyLyricProviderTimeouts() {
        timeoutIntervalForRequest = lyricProviderRequestTimeout
        timeoutIntervalForResource = lyricProviderRequestTimeout
    }
}

protocol LyricProvider {
    var providerName: String { get }
    
    @MainActor
    func fetchNetworkLyrics(trackName: String, trackID: String, currentlyPlayingArtist: String?, currentAlbumName: String?, durationMS: Int?) async throws -> NetworkFetchReturn

    @MainActor
    func search(trackName: String, artistName: String, albumName: String) async throws -> [SongResult]
}

