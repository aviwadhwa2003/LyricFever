//
//  SpotifyLocalFileArtworkService.swift
//  Lyric Fever
//
//  Spotify doesn't expose artwork for "Local Files" tracks anywhere we can read it from the
//  app itself — not via AppleScript (artwork url is nil) and not via the system Now Playing
//  info macOS exposes to other apps (artworkDataBase64 is null too, confirmed live against a
//  playing local file). The only remaining source is the local audio file's own embedded
//  cover art.
//
//  Spotify keeps a readable index of every local file it knows about — path, title, artist,
//  album — in a small binary file at
//  ~/Library/Application Support/Spotify/Users/<account>/local-files.bnk (one per logged-in
//  account). The format isn't documented and isn't pure protobuf, so rather than reverse
//  engineer its exact field framing, this scans the raw bytes for plausible absolute file
//  paths (UTF-8, ending in a known audio extension) and fuzzy-matches them against the
//  track's known title/artist — the same similarity-matching approach NetEase/Kugou/QQMusic
//  already use to pick the right search result.

import Foundation
import AVFoundation
import AppKit
import StringMetric

enum SpotifyLocalFileArtworkService {
    private static let audioExtensions = ["mp3", "m4a", "m4p", "flac", "wav", "aiff", "aif", "wma", "ogg"]

    private static let pathRegex: NSRegularExpression = {
        let extensionAlternation = audioExtensions.joined(separator: "|")
        // Stop at the first invalid-byte replacement character or control character, so this
        // doesn't run past the end of one entry's path into the next entry's binary framing.
        let pattern = #"/[^\x00-\x1F\x{FFFD}]+?\.(?:"# + extensionAlternation + #")"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static func localFilesBankURLs() -> [URL] {
        let fileManager = FileManager.default
        let usersDirectory = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Spotify/Users")
        do {
            return try fileManager.contentsOfDirectory(at: usersDirectory, includingPropertiesForKeys: nil)
                .map { $0.appendingPathComponent("local-files.bnk") }
                .filter { fileManager.fileExists(atPath: $0.path) }
        } catch {
            print("SpotifyLocalFileArtworkService: couldn't list \(usersDirectory.path): \(error)")
            return []
        }
    }

    private static let minimumTitleSimilarity = 0.8

    /// 1 when the file's name (minus extension and a leading track number like "04 ") contains the
    /// track's title or is contained by it, otherwise the fuzzy similarity of the two.
    private static func titleSimilarity(trackName: String, path: String) -> Double {
        var stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        // Leading track numbers, including disc.track forms like "2.04 " or "1-07 "
        if let range = stem.range(of: #"^(?:\d+[\s._-]+)+"#, options: .regularExpression), range.upperBound < stem.endIndex {
            stem.removeSubrange(range)
        }
        guard !stem.isEmpty, !trackName.isEmpty else { return 0 }
        if normalized(stem) == normalized(trackName) {
            return 1.5   // the file is named exactly for the track, not just something containing its title
        }
        if stem.localizedCaseInsensitiveContains(trackName) || trackName.localizedCaseInsensitiveContains(stem) {
            return 1
        }
        return TextSimilarity.editSimilarity(trackName, stem)
    }

    /// The bank is written in 8192-byte blocks, and every block after the first starts with a
    /// two-byte marker (observed as `fe 1f`). A path that straddles a block boundary has the
    /// marker in the middle of it ("/Users/avi" + marker + "wad/Music/..."), so those two bytes
    /// are dropped before scanning for paths.
    private static let blockSize = 8192
    private static let blockMarkerLength = 2

    private static func removingBlockMarkers(from data: Data) -> Data {
        var cleaned = Data()
        cleaned.reserveCapacity(data.count)
        var start = data.startIndex
        var blockIndex = 0
        while start < data.endIndex {
            let end = min(start + blockSize, data.endIndex)
            let contentStart = blockIndex == 0 ? start : min(start + blockMarkerLength, end)
            cleaned.append(data[contentStart..<end])
            start = end
            blockIndex += 1
        }
        return cleaned
    }

    private static func candidatePaths() -> [String] {
        localFilesBankURLs().flatMap { bankURL -> [String] in
            let data: Data
            do {
                data = try Data(contentsOf: bankURL)
            } catch {
                print("SpotifyLocalFileArtworkService: couldn't read \(bankURL.path): \(error)")
                return []
            }
            let text = String(decoding: Self.removingBlockMarkers(from: data), as: UTF8.self)
            let fullRange = NSRange(text.startIndex..., in: text)
            return pathRegex.matches(in: text, range: fullRange).compactMap { match in
                guard let range = Range(match.range, in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    /// How well a file's own album tag fits the album Spotify reports for the playing track.
    /// Higher is better; only candidates in the best tier are considered, so a track on an EP never
    /// borrows the cover of the same song's file on the full album (or the other way round).
    private enum AlbumTier: Int, Comparable {
        case mismatch = 0   // the file's tag names a different album
        case fuzzy = 1      // tag missing/unreadable, or one name only contains the other
        case exact = 2      // same album name, ignoring case, accents and spacing
        static func < (a: AlbumTier, b: AlbumTier) -> Bool { a.rawValue < b.rawValue }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func albumTier(fileAlbum: String?, playingAlbum: String?) -> AlbumTier {
        guard let playingAlbum, !playingAlbum.isEmpty else { return .fuzzy }   // nothing to compare against
        guard let fileAlbum, !fileAlbum.isEmpty else { return .fuzzy }          // untagged (or tags AVFoundation can't read)
        if normalized(fileAlbum) == normalized(playingAlbum) { return .exact }
        return TextSimilarity.namesMatch(fileAlbum, playingAlbum) ? .fuzzy : .mismatch
    }

    /// Finds the on-disk file behind a Spotify "Local Files" track and reads its embedded cover art.
    ///
    /// Files whose names contain the track's title are the candidates (the same song often exists in
    /// several folders: an album, an EP, a single). They are told apart by their own tags, not by
    /// their folder names, which say little: the album's tag has to match the album Spotify reports,
    /// and only a file that actually carries a cover is used. Returns nil if nothing fits, so the
    /// caller falls back to MusicBrainz.
    static func artworkImage(trackName: String, artistName: String, albumName: String?) async -> NSImage? {
        let candidates = candidatePaths()
        guard !candidates.isEmpty else {
            print("SpotifyLocalFileArtworkService: no local-files.bnk entries found")
            return nil
        }

        // Every file that exists and whose name carries the title, best path match first. The path's
        // artist and album only order the files; the tags below decide.
        var titled: [(path: String, score: Double)] = []
        for path in Set(candidates) {
            let titleScore = titleSimilarity(trackName: trackName, path: path)
            guard titleScore >= minimumTitleSimilarity, FileManager.default.fileExists(atPath: path) else { continue }
            var score = titleScore
            if path.localizedCaseInsensitiveContains(artistName) { score += 0.25 }
            if let albumName, !albumName.isEmpty, path.localizedCaseInsensitiveContains(albumName) { score += 0.5 }
            titled.append((path, score))
        }
        titled.sort { $0.score != $1.score ? $0.score > $1.score : $0.path < $1.path }
        guard !titled.isEmpty else {
            print("SpotifyLocalFileArtworkService: no confident match for \(trackName) / \(artistName)")
            return nil
        }

        var loaded: [(path: String, score: Double, tier: AlbumTier, image: NSImage?)] = []
        for candidate in titled.prefix(12) {
            let info = await embeddedInfo(at: URL(fileURLWithPath: candidate.path))
            loaded.append((candidate.path, candidate.score,
                           albumTier(fileAlbum: info.album, playingAlbum: albumName), info.image))
        }
        guard let bestTier = loaded.map(\.tier).max(), bestTier != .mismatch else {
            print("SpotifyLocalFileArtworkService: every file named \(trackName) is tagged with a different album than \(albumName ?? "?")")
            return nil
        }
        // Within the best album tier, the best title/path match that has a cover; when several tie
        // (the same album ripped twice), the sharper cover.
        func area(_ image: NSImage?) -> CGFloat { (image?.size.width ?? 0) * (image?.size.height ?? 0) }
        let withCover = loaded.filter { $0.tier == bestTier && $0.image != nil }
        guard let chosen = withCover.max(by: { a, b in
            a.score != b.score ? a.score < b.score : area(a.image) < area(b.image)
        }) else {
            print("SpotifyLocalFileArtworkService: the file(s) for \(albumName ?? "this album") have no embedded artwork")
            return nil
        }
        print("SpotifyLocalFileArtworkService: using the cover of \(chosen.path) (album tag \(bestTier == .exact ? "matches exactly" : "close"))")
        return chosen.image
    }

    /// The file's album tag and embedded cover (nil when it has none).
    private static func embeddedInfo(at url: URL) async -> (album: String?, image: NSImage?) {
        var (album, image) = await avFoundationInfo(at: url)
        // AVFoundation doesn't reliably expose the tags or the cover art of FLAC files
        if url.pathExtension.lowercased() == "flac" {
            if album == nil { album = FlacPictureReader.albumName(at: url) }
            if image == nil, let data = FlacPictureReader.pictureData(at: url), let flacImage = NSImage(data: data) {
                print("SpotifyLocalFileArtworkService: read the FLAC picture block directly")
                image = flacImage
            }
        }
        return (album, image)
    }

    private static func avFoundationInfo(at url: URL) async -> (album: String?, image: NSImage?) {
        let asset = AVURLAsset(url: url)
        let metadataItems: [AVMetadataItem]
        do {
            metadataItems = try await asset.load(.commonMetadata)
        } catch {
            print("SpotifyLocalFileArtworkService: couldn't load metadata for \(url.path): \(error)")
            return (nil, nil)
        }
        var album: String?
        var image: NSImage?
        for item in metadataItems {
            switch item.commonKey {
            case .commonKeyAlbumName where album == nil:
                album = try? await item.load(.stringValue)
            case .commonKeyArtwork where image == nil:
                if let value = try? await item.load(.value), let data = value as? Data {
                    image = NSImage(data: data)
                }
            default:
                break
            }
        }
        return (album, image)
    }
}
