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
        if let range = stem.range(of: #"^\d+[\s._-]+"#, options: .regularExpression) {
            stem.removeSubrange(range)
        }
        guard !stem.isEmpty, !trackName.isEmpty else { return 0 }
        if stem.localizedCaseInsensitiveContains(trackName) || trackName.localizedCaseInsensitiveContains(stem) {
            return 1
        }
        return editSimilarity(trackName.lowercased(), stem.lowercased())
    }

    /// 1 - (Levenshtein distance / longer length). Stricter than Jaro-Winkler, which scores two unrelated
    /// romanised titles ("Kawaranai kara koso" / "Kinou Karano Eshaku") as ~0.87 because they share a
    /// start and a letter pattern.
    static func editSimilarity(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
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
            let text = String(decoding: data, as: UTF8.self)
            let fullRange = NSRange(text.startIndex..., in: text)
            return pathRegex.matches(in: text, range: fullRange).compactMap { match in
                guard let range = Range(match.range, in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    /// Finds the on-disk file behind a Spotify "Local Files" track by fuzzy-matching its known
    /// title/artist against every local file path Spotify has indexed, then reads that file's
    /// embedded cover art. Returns nil if nothing clears a reasonable confidence bar, or if the
    /// matched file has no embedded artwork.
    static func artworkImage(trackName: String, artistName: String, albumName: String?) async -> NSImage? {
        let candidates = candidatePaths()
        guard !candidates.isEmpty else {
            print("SpotifyLocalFileArtworkService: no local-files.bnk entries found")
            return nil
        }

        var best: (path: String, score: Double)?
        for path in candidates {
            let titleScore = titleSimilarity(trackName: trackName, path: path)
            // The title has to match on its own. Artist and album only break ties: the artist's
            // name is in every one of their files' paths, so letting it count towards the bar
            // matched a different song (on another album) by the same artist.
            guard titleScore >= minimumTitleSimilarity else { continue }
            var score = titleScore
            if path.localizedCaseInsensitiveContains(artistName) {
                score += 0.25
            }
            if let albumName, !albumName.isEmpty, path.localizedCaseInsensitiveContains(albumName) {
                score += 0.5
            }
            if best == nil || score > best!.score {
                best = (path, score)
            }
        }

        guard let best else {
            print("SpotifyLocalFileArtworkService: no confident match for \(trackName) / \(artistName)")
            return nil
        }

        guard FileManager.default.fileExists(atPath: best.path) else {
            print("SpotifyLocalFileArtworkService: matched path no longer exists: \(best.path)")
            return nil
        }

        print("SpotifyLocalFileArtworkService: matched \(best.path) (score \(best.score)), reading embedded artwork")
        let image = await embeddedArtwork(at: URL(fileURLWithPath: best.path))
        print("SpotifyLocalFileArtworkService: embedded artwork \(image == nil ? "not found" : "found")")
        return image
    }

    private static func embeddedArtwork(at url: URL) async -> NSImage? {
        if let image = await avFoundationArtwork(at: url) {
            return image
        }
        // AVFoundation doesn't reliably expose cover art embedded in FLAC files
        if url.pathExtension.lowercased() == "flac",
           let data = FlacPictureReader.pictureData(at: url),
           let image = NSImage(data: data) {
            print("SpotifyLocalFileArtworkService: read the FLAC picture block directly")
            return image
        }
        return nil
    }

    private static func avFoundationArtwork(at url: URL) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let metadataItems: [AVMetadataItem]
        do {
            metadataItems = try await asset.load(.commonMetadata)
        } catch {
            print("SpotifyLocalFileArtworkService: couldn't load metadata for \(url.path): \(error)")
            return nil
        }
        for item in metadataItems where item.commonKey == .commonKeyArtwork {
            do {
                guard let value = try await item.load(.value) else { continue }
                if let data = value as? Data, let image = NSImage(data: data) {
                    return image
                }
            } catch {
                print("SpotifyLocalFileArtworkService: couldn't load artwork value for \(url.path): \(error)")
            }
        }
        return nil
    }
}
