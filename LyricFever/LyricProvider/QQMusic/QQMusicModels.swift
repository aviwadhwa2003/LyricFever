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

/// fcg_play_single_song.fcg, asked for the album and length, which the search endpoint leaves out.
struct QQMusicSongDetailResponse: Decodable {
    let data: [Song]

    struct Song: Decodable {
        let album: Album
        /// Length in seconds.
        let interval: Int?

        struct Album: Decodable {
            let name: String
        }
    }
}
