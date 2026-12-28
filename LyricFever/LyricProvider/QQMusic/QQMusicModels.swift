//
//  QQMusicModels.swift
//  Lyric Fever
//
//  Response shape for QQ Music's smartbox_new.fcg search endpoint, confirmed by hitting it
//  directly: GET c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?key=<term>&format=json returns
//  { "data": { "song": { "itemlist": [ { "id": "97773", "mid": "...", "name": "...",
//  "singer": "周杰伦" } ] } } } — note `id` is a numeric string and `singer` is a single,
//  comma/slash-joined string (not an array of objects), unlike NetEase/Kugou's search shapes.
//

import Foundation

struct QQMusicSearchResponse: Decodable {
    let code: Int
    let data: DataField

    struct DataField: Decodable {
        let song: SongList

        struct SongList: Decodable {
            let itemlist: [QQMusicSongItem]
        }
    }
}

struct QQMusicSongItem: Decodable {
    let id: String
    let mid: String
    let name: String
    let singer: String
}

/// client_search_cp: `{ "code": 0, "data": { "song": { "list": [ … ] } } }`.
struct QQMusicFullSearchResponse: Decodable {
    let code: Int
    let data: DataField

    struct DataField: Decodable {
        let song: SongList

        struct SongList: Decodable {
            let list: [Song]
        }
    }

    struct Song: Decodable {
        let songid: Int
        let songname: String
        let singer: [Singer]
        let albumname: String
        /// Length in seconds.
        let interval: Int

        struct Singer: Decodable {
            let name: String
        }
    }
}
