//
//  SongObject+CoreDataProperties.swift
//  SpotifyLyricsInMenubar
//
//  Created by Avi Wadhwa on 06/08/23.
//
//

import Foundation
import CoreData


extension SongObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<SongObject> {
        return NSFetchRequest<SongObject>(entityName: "SongObject")
    }

    @NSManaged public var downloadDate: Date
    @NSManaged public var id: String
    @NSManaged public var title: String
    @NSManaged public var language: String
    @NSManaged public var lyricsWords: [String]
    @NSManaged public var lyricsTimestamps: [TimeInterval]
    /// [word-sync] Per-word timings, JSON-encoded and aligned with `lyricsTimestamps` (see
    /// `SongObject.wordTimingsData(for:)`). nil for line-synced lyrics.
    @NSManaged public var lyricsWordTimings: Data?
    /// Which provider the lyrics came from. nil for lyrics saved before this was recorded.
    @NSManaged public var provider: String?

}

extension SongObject : Identifiable {

}

extension SongObject {
    /// [word-sync] One entry per line, nil where a line has no word timings; nil overall when no line has any,
    /// so line-synced lyrics store nothing.
    static func wordTimingsData(for lines: [LyricLine]) -> Data? {
        guard lines.contains(where: { $0.wordTimings?.isEmpty == false }) else { return nil }
        return try? JSONEncoder().encode(lines.map(\.wordTimings))
    }

    /// The saved lines, with their word timings when they were stored. Timings are only used when they line
    /// up one-to-one with the stored lines; anything else (older rows, a changed line count) falls back to
    /// line sync rather than highlighting the wrong words.
    var lyricLines: [LyricLine] {
        let timings = lyricsWordTimings.flatMap { try? JSONDecoder().decode([[LyricWord]?].self, from: $0) }
        let aligned = timings?.count == lyricsTimestamps.count ? timings : nil
        return zip(lyricsTimestamps, lyricsWords).enumerated().map { index, pair in
            LyricLine(startTime: pair.0, words: pair.1, wordTimings: aligned?[index])
        }
    }
}
