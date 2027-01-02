//
//  Extensions.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import Foundation


struct PluralLRCLIBLyrics: Decodable {
    let lyrics: [LRCLIBLyrics]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [LRCLIBLyrics] = []
        while !container.isAtEnd {
            // Advance exactly once, even when a malformed entry cannot decode.
            let item = try container.superDecoder()
            if let lyric = try? LRCLIBLyrics(from: item) {
                decoded.append(lyric)
            }
        }
        self.lyrics = decoded
    }
}
