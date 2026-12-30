//
//  LyricsStyle.swift
//  Lyric Fever
//
//  Every size, opacity and position used by the fullscreen lyrics.
//

#if os(macOS)
import AppKit

/// Sizes were measured against Apple Music's fullscreen lyrics on a 1512pt-wide display.
struct LyricsStyle {
    var lyricFont: NSFont { .boldSystemFont(ofSize: 51) }
    var translationFont: NSFont { .systemFont(ofSize: 33, weight: .semibold) }
    /// A bracketed aside, at 58% of the lyric's size.
    var asideFont: NSFont { .boldSystemFont(ofSize: 51 * 0.58) }

    /// Space around each line, on all four sides.
    var linePadding: CGFloat { 26 }
    var translationGap: CGFloat { 3 }
    /// Space left free to the right of the column.
    var trailingInset: CGFloat { 50 }
    var minimumLineHeight: CGFloat { 50 }

    let upcomingOpacity: CGFloat = 0.35
    /// Applied on top of the line's opacity, so a translation is clearly secondary to its lyric.
    let translationOpacity: CGFloat = 0.7

    /// Blur grows with each line away from the current one, up to the maximum.
    func blurRadius(linesAway: Int) -> CGFloat {
        min(CGFloat(linesAway) * 2.25, 9)
    }

    /// Where the middle of the current lyric sits, from the top of the pane (measured off Apple Music).
    let anchorFraction: CGFloat = 0.38
    /// How many lines either side of the current one move individually when the lyrics scroll.
    let animatedNeighbours = 20
}
#endif
