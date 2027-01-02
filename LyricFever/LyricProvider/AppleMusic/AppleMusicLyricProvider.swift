//
//  AppleMusicLyricProvider.swift
//  Lyric Fever
//
//  Fetches official time-synced TTML lyrics (syllable-synced with line-synced fallback)
//  directly from Apple Music's web catalog API using the user's own Apple Music session token.
//

import Foundation
import StringMetric

enum AppleMusicLyricError: LocalizedError {
    case missingMediaUserToken
    case developerTokenUnavailable
    case unauthorizedToken
    case invalidResponse(Int)
    case noMatchingSong

    var errorDescription: String? {
        switch self {
        case .missingMediaUserToken:
            return String(localized: "Apple Music media-user-token is not configured.")
        case .developerTokenUnavailable:
            return String(localized: "Unable to fetch Apple Music web developer token. Please check your network connection.")
        case .unauthorizedToken:
            return String(localized: "Apple Music token is invalid or expired. Please sign in again or update your media-user-token.")
        case .invalidResponse(let code):
            return String(localized: "Apple Music API returned HTTP status \(code).")
        case .noMatchingSong:
            return String(localized: "No matching track found in the Apple Music catalog.")
        }
    }
}

private struct AppleMusicStorefrontResponse: Decodable {
    struct Storefront: Decodable {
        let id: String
    }
    let data: [Storefront]
}

private struct AppleMusicCatalogSearchResponse: Decodable {
    struct Results: Decodable {
        struct SongList: Decodable {
            let data: [AppleMusicCatalogSong]
        }
        let songs: SongList?
    }
    let results: Results
}

struct AppleMusicCatalogSong: Decodable {
    struct Attributes: Decodable {
        let name: String
        let artistName: String
        let albumName: String?
        let durationInMillis: Int?
        let hasLyrics: Bool?
        let hasTimeSyncedLyrics: Bool?
    }
    let id: String
    let attributes: Attributes
}

private struct AppleMusicLyricsResponse: Decodable {
    struct LyricResource: Decodable {
        struct Attributes: Decodable {
            let ttml: String?
        }
        let id: String?
        let attributes: Attributes?
    }
    let data: [LyricResource]
}

class AppleMusicLyricProvider: LyricProvider {
    var providerName = "Apple Music Lyric Provider"

    private let session: URLSession
    private var cachedDeveloperToken: String?
    private var cachedDeveloperTokenExp: TimeInterval = 0

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"

    init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = [
            "User-Agent": Self.userAgent
        ]
        config.applyLyricProviderTimeouts()
        self.session = URLSession(configuration: config)
    }

    // MARK: - Developer Token Extraction

    private func getDeveloperToken(forceRefresh: Bool = false) async throws -> String {
        let now = Date().timeIntervalSince1970
        if !forceRefresh, let token = cachedDeveloperToken, now < cachedDeveloperTokenExp - 300 {
            return token
        }

        guard let browseURL = URL(string: "https://music.apple.com/us/browse") else {
            throw AppleMusicLyricError.developerTokenUnavailable
        }

        let (htmlData, _) = try await session.data(from: browseURL)
        let html = String(decoding: htmlData, as: UTF8.self)

        // Find main JS bundle path like /assets/index~XXXXXXXX.js
        let jsPathRegex = try NSRegularExpression(pattern: #"/assets/index[^"'\s]+\.js"#)
        let htmlRange = NSRange(html.startIndex..., in: html)
        let jsMatches = jsPathRegex.matches(in: html, range: htmlRange)
        let jsPaths: [String] = jsMatches.compactMap { match in
            Range(match.range, in: html).map { String(html[$0]) }
        }

        let jwtRegex = try NSRegularExpression(pattern: #"eyJ[A-Za-z0-9_\-]+\.eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+"#)

        for path in jsPaths.prefix(3) {
            guard let jsURL = URL(string: "https://music.apple.com\(path)") else { continue }
            let (jsData, _) = try await session.data(from: jsURL)
            let js = String(decoding: jsData, as: UTF8.self)

            let jsRange = NSRange(js.startIndex..., in: js)
            let tokenMatches = jwtRegex.matches(in: js, range: jsRange)

            var fallbackToken: (token: String, exp: TimeInterval)?

            for match in tokenMatches {
                guard let range = Range(match.range, in: js) else { continue }
                let candidate = String(js[range])
                if let payload = decodeJWTPayload(candidate) {
                    let exp = (payload["exp"] as? TimeInterval) ?? (now + 3600 * 24)
                    if (payload["iss"] as? String) == "AMPWebPlay" {
                        cachedDeveloperToken = candidate
                        cachedDeveloperTokenExp = exp
                        print("AppleMusicLyricProvider: fetched AMPWebPlay developer token")
                        return candidate
                    }
                    if fallbackToken == nil {
                        fallbackToken = (candidate, exp)
                    }
                }
            }

            if let fallback = fallbackToken {
                cachedDeveloperToken = fallback.token
                cachedDeveloperTokenExp = fallback.exp
                print("AppleMusicLyricProvider: fetched fallback developer token")
                return fallback.token
            }
        }

        throw AppleMusicLyricError.developerTokenUnavailable
    }

    private func decodeJWTPayload(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }

    // MARK: - Request Builder

    private func makeAmpRequest(url: URL, developerToken: String, mediaUserToken: String?) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: lyricProviderRequestTimeout)
        request.setValue("Bearer \(developerToken)", forHTTPHeaderField: "Authorization")
        request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let mediaUserToken, !mediaUserToken.isEmpty {
            request.setValue(mediaUserToken, forHTTPHeaderField: "Media-User-Token")
        }
        return request
    }

    // MARK: - Token Verification & Storefront Detection

    @MainActor
    func verifyTokenAndFetchStorefront(mediaUserToken rawToken: String) async throws -> String {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw AppleMusicLyricError.missingMediaUserToken
        }

        let devToken = try await getDeveloperToken()
        guard let url = URL(string: "https://amp-api.music.apple.com/v1/me/storefront") else {
            throw URLError(.badURL)
        }

        let request = makeAmpRequest(url: url, developerToken: devToken, mediaUserToken: token)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        if status == 401 || status == 403 {
            throw AppleMusicLyricError.unauthorizedToken
        }
        guard status == 200 else {
            throw AppleMusicLyricError.invalidResponse(status)
        }

        let decoded = try JSONDecoder().decode(AppleMusicStorefrontResponse.self, from: data)
        let storefront = decoded.data.first?.id ?? "us"
        ViewModel.shared.userDefaultStorage.appleMusicStorefront = storefront
        return storefront
    }

    // MARK: - Catalog Search & Scoring

    private func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stripParentheticals(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*[\(\[（【][^\)\]）】]*[\)\]）】]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func searchCatalog(
        term: String,
        storefront: String,
        developerToken: String,
        mediaUserToken: String
    ) async throws -> [AppleMusicCatalogSong] {
        var components = URLComponents(string: "https://amp-api.music.apple.com/v1/catalog/\(storefront)/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components.url else { return [] }

        let request = makeAmpRequest(url: url, developerToken: developerToken, mediaUserToken: mediaUserToken)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw AppleMusicLyricError.unauthorizedToken
        }
        guard status == 200 else {
            return []
        }

        let decoded = try JSONDecoder().decode(AppleMusicCatalogSearchResponse.self, from: data)
        return decoded.results.songs?.data ?? []
    }

    private func scoreCandidate(
        _ song: AppleMusicCatalogSong,
        targetTrack: String,
        targetArtist: String?,
        targetAlbum: String?,
        targetDurationMS: Int?
    ) -> Double? {
        let normTargetTrack = normalize(targetTrack)
        let normCandidateTrack = normalize(song.attributes.name)
        let normTargetBase = normalize(stripParentheticals(targetTrack))
        let normCandidateBase = normalize(stripParentheticals(song.attributes.name))

        // 1. Strictly reject variant mismatches (e.g. Remix / Live / Demo / Instrumental vs original)
        let variantKeywords = [
            "live", "remix", "karaoke", "instrumental", "acappella", "acapella",
            "demo", "acoustic", "sped up", "slowed", "伴奏", "现场", "翻唱"
        ]
        for keyword in variantKeywords {
            let targetHas = normTargetTrack.contains(keyword)
            let candidateHas = normCandidateTrack.contains(keyword)
            if candidateHas != targetHas {
                return nil
            }
        }

        // 2. Require a real title match — never match another song from the same album
        //    just because artist, album, and duration happen to match.
        var score: Double = 0
        if normCandidateTrack == normTargetTrack {
            score += 60
        } else if !normTargetBase.isEmpty && normCandidateBase == normTargetBase {
            score += 48
        } else {
            let sim = normCandidateBase.distanceJaroWinkler(between: normTargetBase)
            guard sim >= 0.85 else {
                return nil
            }
            score += sim * 40
        }

        // 3. Reject large duration mismatches (> 12s difference means timestamps will be out of sync)
        if let targetDurationMS, targetDurationMS > 0, let candidateDuration = song.attributes.durationInMillis {
            let diff = abs(candidateDuration - targetDurationMS)
            if diff > 12_000 {
                return nil
            } else if diff <= 2500 {
                score += 25
            } else if diff <= 6000 {
                score += 12
            }
        }

        // 4. Score artist match (and reject completely unrelated artists when artist is known)
        if let targetArtist, !targetArtist.isEmpty {
            let normTargetArtist = normalize(targetArtist)
            let normCandidateArtist = normalize(song.attributes.artistName)
            if normCandidateArtist == normTargetArtist {
                score += 40
            } else if normCandidateArtist.contains(normTargetArtist) || normTargetArtist.contains(normCandidateArtist) {
                score += 28
            } else {
                let sim = normCandidateArtist.distanceJaroWinkler(between: normTargetArtist)
                if sim < 0.65 {
                    return nil
                }
                score += sim * 20
            }
        }

        if let targetAlbum, !targetAlbum.isEmpty, let candidateAlbum = song.attributes.albumName {
            let normTargetAlbum = normalize(targetAlbum)
            let normCandidateAlbum = normalize(candidateAlbum)
            if normCandidateAlbum == normTargetAlbum {
                score += 20
            } else if normCandidateAlbum.contains(normTargetAlbum) || normTargetAlbum.contains(normCandidateAlbum) {
                score += 12
            }
        }

        if song.attributes.hasTimeSyncedLyrics == true {
            score += 15
        } else if song.attributes.hasLyrics == true {
            score += 5
        }

        return score
    }

    // MARK: - TTML Lyrics Fetch

    private func fetchTTML(
        songID: String,
        storefront: String,
        developerToken: String,
        mediaUserToken: String
    ) async throws -> [LyricLine] {
        // 1. Try syllable-lyrics first (word-by-word karaoke TTML), then fall back to line-synced /lyrics
        for endpoint in ["syllable-lyrics", "lyrics"] {
            guard let url = URL(string: "https://amp-api.music.apple.com/v1/catalog/\(storefront)/songs/\(songID)/\(endpoint)") else {
                continue
            }
            let request = makeAmpRequest(url: url, developerToken: developerToken, mediaUserToken: mediaUserToken)
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0

            if status == 401 || status == 403 {
                throw AppleMusicLyricError.unauthorizedToken
            }
            guard status == 200 else {
                continue
            }

            if let decoded = try? JSONDecoder().decode(AppleMusicLyricsResponse.self, from: data),
               let ttml = decoded.data.first?.attributes?.ttml,
               !ttml.isEmpty {
                let parsed = AppleMusicTTMLParser.parse(ttml)
                if !parsed.isEmpty {
                    print("AppleMusicLyricProvider: parsed \(parsed.count) lines from \(endpoint) for songID \(songID)")
                    return parsed
                }
            }
        }
        return []
    }

    // MARK: - LyricProvider Conformance

    @MainActor
    func fetchNetworkLyrics(
        trackName: String,
        trackID: String,
        currentlyPlayingArtist: String?,
        currentAlbumName: String?
    ) async throws -> NetworkFetchReturn {
        let storage = ViewModel.shared.userDefaultStorage
        guard storage.preferAppleMusicLyrics else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }
        let mediaUserToken = storage.appleMusicMediaUserToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mediaUserToken.isEmpty else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }

        let devToken = try await getDeveloperToken()
        let storefront = storage.appleMusicStorefront.isEmpty ? "us" : storage.appleMusicStorefront
        let targetDurationMS = ViewModel.shared.duration > 0 ? ViewModel.shared.duration : nil

        let primaryQuery = [trackName, currentlyPlayingArtist].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        guard !primaryQuery.isEmpty else {
            return NetworkFetchReturn(lyrics: [], colorData: nil)
        }

        var storefrontsToTry = [storefront]
        if storefront != "us" {
            storefrontsToTry.append("us")
        }

        for sf in storefrontsToTry {
            try Task.checkCancellation()
            var candidates = try await searchCatalog(
                term: primaryQuery,
                storefront: sf,
                developerToken: devToken,
                mediaUserToken: mediaUserToken
            )

            // Retry with cleaned title if parentheticals prevented search matches
            if candidates.isEmpty {
                let cleanedTitle = stripParentheticals(trackName)
                if cleanedTitle != trackName, !cleanedTitle.isEmpty {
                    let retryQuery = [cleanedTitle, currentlyPlayingArtist].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                    candidates = try await searchCatalog(
                        term: retryQuery,
                        storefront: sf,
                        developerToken: devToken,
                        mediaUserToken: mediaUserToken
                    )
                }
            }

            guard !candidates.isEmpty else { continue }

            let ranked: [(song: AppleMusicCatalogSong, score: Double)] = candidates
                .compactMap { song in
                    guard let score = scoreCandidate(
                        song,
                        targetTrack: trackName,
                        targetArtist: currentlyPlayingArtist,
                        targetAlbum: currentAlbumName,
                        targetDurationMS: targetDurationMS
                    ) else {
                        return nil
                    }
                    return (song: song, score: score)
                }
                .sorted { $0.score > $1.score }

            // Try top 2 eligible matches (e.g. album vs single release of the same recording)
            for item in ranked.prefix(2) {
                guard item.score >= 50 else { continue }
                guard item.song.attributes.hasTimeSyncedLyrics != false else { continue }
                try Task.checkCancellation()
                let lines = try await fetchTTML(
                    songID: item.song.id,
                    storefront: sf,
                    developerToken: devToken,
                    mediaUserToken: mediaUserToken
                )
                if !lines.isEmpty {
                    return NetworkFetchReturn(lyrics: lines, colorData: nil)
                }
            }
        }

        return NetworkFetchReturn(lyrics: [], colorData: nil)
    }

    @MainActor
    func search(trackName: String, artistName: String) async throws -> [SongResult] {
        let storage = ViewModel.shared.userDefaultStorage
        let mediaUserToken = storage.appleMusicMediaUserToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mediaUserToken.isEmpty else {
            return []
        }

        let devToken = try await getDeveloperToken()
        let storefront = storage.appleMusicStorefront.isEmpty ? "us" : storage.appleMusicStorefront
        let query = [trackName, artistName].filter { !$0.isEmpty }.joined(separator: " ")
        guard !query.isEmpty else { return [] }

        let candidates = try await searchCatalog(
            term: query,
            storefront: storefront,
            developerToken: devToken,
            mediaUserToken: mediaUserToken
        )

        var results: [SongResult] = []
        for song in candidates.prefix(3) {
            try Task.checkCancellation()
            if let lines = try? await fetchTTML(
                songID: song.id,
                storefront: storefront,
                developerToken: devToken,
                mediaUserToken: mediaUserToken
            ), !lines.isEmpty {
                results.append(SongResult(
                    lyricType: "Apple Music",
                    songName: song.attributes.name,
                    albumName: song.attributes.albumName ?? "",
                    artistName: song.attributes.artistName,
                    lyrics: lines
                ))
            }
        }
        return results
    }
}
