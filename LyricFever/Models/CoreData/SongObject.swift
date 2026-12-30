//
//  SongObject+CoreDataClass.swift
//  SpotifyLyricsInMenubar
//
//  Created by Avi Wadhwa on 06/08/23.
//
//

import Foundation
import CoreData

@objc(SongObject)
public class SongObject: NSManagedObject {
    enum CodingKeys: String, CodingKey {
        case lines, language, syncType
    }
    
    convenience init(from LocalLyrics: [LyricLine], with context: NSManagedObjectContext, trackID: String, trackName: String, provider: String? = nil) {
        self.init(context: context)
        self.id = trackID
        self.title = trackName
        self.provider = provider?.replacingOccurrences(of: " Lyric Provider", with: "")
        self.downloadDate = Date.now
        self.language = ""
        if !LocalLyrics.isEmpty {
            self.lyricsTimestamps = LocalLyrics.map {$0.startTimeMS}
            self.lyricsWords = LocalLyrics.map {$0.words}
            self.lyricsWordTimings = SongObject.wordTimingsData(for: LocalLyrics)
        } else {
            self.lyricsTimestamps = []
            self.lyricsWords = []
            self.lyricsWordTimings = nil
        }
        
    }
}
