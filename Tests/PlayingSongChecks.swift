// From the project root:
// swiftc LyricFever/{Services/TextSimilarity,LyricProvider/PlayingSong,LyricProvider/QQMusic/QQMusicModels}.swift Tests/PlayingSongChecks.swift -o /tmp/playing-song-checks && /tmp/playing-song-checks
import Foundation

@main
enum PlayingSongChecks {
    static func main() throws {
        let song = PlayingSong(trackName: "Amber Garden", artistName: "Nova", albumName: "Delta", durationMS: 190_000)
        func matches(_ title: String, artist: String = "Nova", album: String = "Delta", ms: Int? = 190_000) -> Bool {
            song.score(title: title, artist: artist, album: album, durationMS: ms) != nil
        }
        precondition(!matches("Violet Gate"))
        precondition(!matches("Amber Garden", artist: "June"))
        precondition(!matches("Amber Garden", artist: "Supernova"))
        precondition(!matches("Amber Garden", artist: ""))
        precondition(!matches("Amber Garden", ms: 200_000))
        precondition(!matches("Amber Garden", ms: Int.max))
        precondition(!matches("Amber Garden", ms: Int.min))
        precondition(matches("Amber Garden", ms: nil))
        precondition(matches(" Amber Gárden ", artist: "NOVA", album: "", ms: 188_000))
        precondition(matches("Amber Garden (feat. June)", artist: "Nova, June"))
        precondition(matches("Amber Garden - 2026 Remaster"))
        for label in ["Remix", "Live", "Demo", "Instrumental", "Acoustic", "伴奏", "現場版", "合唱伴唱", "Radio Edit"] {
            precondition(!matches("Amber Garden (\(label))"))
        }
        let chinese = PlayingSong(trackName: "風與雲", artistName: "記錄員", albumName: "相冊", durationMS: 90_000)
        precondition(chinese.score(title: "风与云", artist: "记录员", album: "相册", durationMS: 90_500) != nil)
        precondition(chinese.score(title: "风与云", artist: "记录员", album: "相册", durationMS: 100_000) == nil)
        let data = Data(#"""
        {"code":0,"data":{"song":{"list":[
        {"songid":1,"songname":"Violet Gate","singer":[{"name":"Nova"}],"albumname":"Delta","interval":190},
        {"songid":2,"songname":"Amber Garden","singer":[{"name":"Nova"}],"albumname":"Echo","interval":190},
        {"songid":3,"songname":"Amber Garden","singer":[{"name":"Nova"}],"albumname":"Delta","interval":190},
        {"songid":4,"songname":"Amber Garden","singer":[{"name":"Nova"}],"albumname":"Delta","interval":190}
        ]}}}
        """#.utf8)
        let items = try JSONDecoder().decode(QQMusicSearchResponse.self, from: data).data.song.list
        let matchesInOrder = song.ranked(items) { item in
            song.score(title: item.songname, artist: item.singer.map(\.name).joined(separator: ", "),
                       album: item.albumname, durationMS: item.interval * 1000)
        }
        precondition(matchesInOrder.map(\.songid) == [3, 4, 2])
        print("PlayingSong checks passed")
    }
}
