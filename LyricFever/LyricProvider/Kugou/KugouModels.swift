//
//  KugouModels.swift
//  Lyric Fever
//
//  Response shapes for Kugou's three-step search -> candidates -> lyrics flow. Ported from
//  MxIris-LyricsX-Project/LyricsKit (https://github.com/MxIris-LyricsX-Project/LyricsKit).
//
//  This file is a modified version of a file from LyricsKit and, unlike the rest of
//  this project, is licensed under the Mozilla Public License, v. 2.0. This Source Code
//  Form is subject to the terms of the MPL: if a copy of the MPL was not distributed with
//  this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//  Original source: https://github.com/MxIris-LyricsX-Project/LyricsKit
//

import Foundation

struct KugouSearchResult: Decodable {
    let data: DataField

    struct DataField: Decodable {
        let info: [Info]
    }

    struct Info: Decodable {
        let hash: String
        let albumAudioID: Int
        let albumName: String?
        let transParam: TransParam?

        enum CodingKeys: String, CodingKey {
            case hash
            case albumAudioID = "album_audio_id"
            case albumName = "album_name"
            case transParam = "trans_param"
        }

        struct TransParam: Decodable {
            let unionCover: String?

            enum CodingKeys: String, CodingKey {
                case unionCover = "union_cover"
            }
        }
    }
}

struct KugouSearchCandidates: Decodable {
    let candidates: [Candidate]

    struct Candidate: Decodable {
        let id: String
        let accesskey: String
        let song: String
        let singer: String
        let duration: Int // msec
    }
}

struct KugouLyricsResponse: Decodable {
    // A base64 string in the JSON decodes straight to Data via the default JSONDecoder
    // behavior for Data-typed properties.
    let content: Data
    let fmt: String
}
