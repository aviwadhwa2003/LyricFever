// From the repository root on macOS:
// swiftc LyricFever/Models/{LyricLine.swift,LyricsParser/*.swift} \
//   LyricFever/LyricProvider/{PetitLyrics/PetitLyricsParser,SpicyLyrics/SpicyLyricsModels}.swift \
//   LyricFever/Views/SearchView/LyricPreviewNSTableView.swift \
//   Tests/TimestampRegression.swift -o /tmp/lyric-times && /tmp/lyric-times
// For Lyricsfile coverage include LRCLIB{Lyricsfile,Lyrics,Extensions}.swift and link the project's Yams dependency.
import Foundation

@main
struct TimestampRegression {
    @MainActor static func main() throws {
        let limit = Double(Int32.max)
        precondition(LyricLine.isValidTimestamp(0))
        precondition(LyricLine.isValidTimestamp(limit))
        precondition(LyricPreviewNSTableView.Coordinator.formattedTime(63_500) == "1:03")
        for time in [Double.nan, .infinity, -.infinity, -1, limit + 1] {
            precondition(!LyricLine.isValidTimestamp(time))
            precondition(LyricPreviewNSTableView.Coordinator.formattedTime(time) == "--:--")
        }

        func parse(_ text: String) -> [Double] {
            LyricsParser(lyrics: text).lyrics.map(\.startTimeMS)
        }
        precondition(parse("[offset:+500]\n[01:02.5][00:00.125]sample") == [0, 62_000])
        precondition(parse("[offset:-50]\n[1:02:03.25]sample") == [3_723_300])
        precondition(parse("[offset:-1]\n[35791:23.647]sample").isEmpty)
        for tag in ["0:NaN", "0:inf", "0:-0.1", "0:bad", "0:1e999", "0:", "0::1", "35791:24",
                    String(repeating: "9", count: 500) + ":00"] {
            precondition(parse("[\(tag)]bad\n[00:02]ok") == [2_000])
        }
        for raw in ["nan", "infinity", "-inf", "1e999", "-2147483648", "invalid"] {
            precondition(parse("[offset:\(raw)]\n[00:02]ok") == [2_000])
        }
        func decode(_ raw: String) -> LyricLine? {
            let input = #"{"startTimeMs":"\#(raw)","words":"sample"}"#
            return try? JSONDecoder().decode(LyricLine.self, from: Data(input.utf8))
        }
        precondition(decode("1000.25")?.startTimeMS == 1000.25)
        for bad in ["", "NaN", "inf", "-1", "1e999", "2147483648", "oops"] {
            precondition(decode(bad) == nil)
        }

        let word = LyricWord(text: "a", startTimeMS: 500, durationMS: .nan)
        precondition(LyricLine(startTime: 500, words: "a", wordTimings: [word]).wordTimings == nil)
        let xml = "<root><line><word><starttime>NaN</starttime><endtime>10</endtime></word></line></root>"
        precondition(PetitLyricsParser.lines(from: Data(xml.utf8)).isEmpty)
        let spicy = #"{"Type":"Line","Content":[{"Type":"Vocal","Text":"a","StartTime":1e308}]}"#
        let body = try JSONDecoder().decode(SpicyLyricsBody.self, from: Data(spicy.utf8))
        precondition(body.lyrics.isEmpty)
        #if canImport(Yams)
        let yaml = """
        version: "1.0"
        lines:
          - { text: "bad", start_ms: -1 }
          - text: "sample"
            start_ms: 0
            words:
              - { text: "a", start_ms: 1, end_ms: \(Int.min) }
              - { text: "b", start_ms: \(Int.max) }
        """
        let lines = LRCLIBLyricsfile.decodeLyrics(input: yaml)
        precondition(lines?.count == 1 && lines?.first?.wordTimings?.first?.durationMS == 0)
        let search = #"""
        [{},null,{"bad":true},{"id":1,"name":"A","trackName":"A","artistName":"B","albumName":"C",
        "duration":15,"instrumental":false,"syncedLyrics":"[00:01.234]valid"}]
        """#
        let results = try JSONDecoder().decode(PluralLRCLIBLyrics.self, from: Data(search.utf8))
        precondition(results.lyrics.count == 1 && results.lyrics.first?.lyrics.first?.startTimeMS == 1234)
        print("Lyricsfile integer boundaries and mixed LRCLIB results passed")
        #endif
        print("Timestamp regression passed")
    }
}
