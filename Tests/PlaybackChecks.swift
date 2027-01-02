import Foundation

@main
struct PlaybackChecks {
    static func main() {
        let original = NetworkFetchReturn(lyrics: [
            LyricLine(startTime: 2000, words: "A"),
            LyricLine(startTime: 2000, words: "B"),
            LyricLine(startTime: .nan, words: "Invalid"),
            LyricLine(startTime: 1000, words: "Intro"),
            LyricLine(startTime: 3000, words: "\n "),
            LyricLine(startTime: 9000, words: "Now Playing: Fixture")
        ])
        let lines = original.cleaned(legacyTitle: "Fixture").lyrics
        precondition(lines.map(\.words) == ["Intro", "A", "B"])
        precondition(original.lyrics.count == 6)
        precondition(original.cleaned(legacyTitle: "Other").lyrics.count == 4)
        precondition(lines.lyricPosition(at: 0) == (nil, 1000))
        precondition(lines.lyricPosition(at: 1000) == (0, 1000))
        precondition(lines.lyricPosition(at: 2000) == (2, nil))
        precondition(lines.lyricPosition(at: 5000) == (2, nil))
        precondition(lines.lyricPosition(at: 500) == (nil, 500))
        precondition(lines.lyricPosition(at: -500) == (nil, 1500))
        precondition(lines.lyricPosition(at: .infinity) == (nil, nil))
        precondition([LyricLine]().lyricPosition(at: 1) == (nil, nil))
        let single = NetworkFetchReturn(lyrics: [lines[0]]).cleaned().lyrics
        precondition(single.lyricPosition(at: 1500) == (0, nil))
        print("Playback and cache normalization checks passed")
    }
}
