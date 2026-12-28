//
//  QQMusicModels.swift
//  Lyric Fever
//
//  Response shape for QQ Music's client_search_cp search endpoint, confirmed by hitting it directly:
//  GET c.y.qq.com/soso/fcgi-bin/client_search_cp?w=<term>&format=json returns
//  { "code": 0, "data": { "song": { "list": [ { "songid": 97773, "songname": "晴天",
//  "singer": [ { "name": "周杰伦" } ], "albumname": "叶惠美", "interval": 269 } ] } } }
//

import Foundation

struct QQMusicSearchResponse: Decodable {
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
