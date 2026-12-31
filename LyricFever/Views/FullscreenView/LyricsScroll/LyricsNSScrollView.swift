//
//  LyricsNSScrollView.swift
//  Lyric Fever
//
//  Custom AppKit lyrics list for the fullscreen view: turns SwiftUI's inputs into what should be
//  on screen. NonScrollableScrollView.apply(_:) works out what changed and animates to suit.
//

#if os(macOS)
import SwiftUI

struct LyricsNSScrollView: NSViewRepresentable {

    let lyrics:                  [LyricLine]
    let currentIndex:            Int?
    let romanizedLyrics:         [String]
    let chineseConversionLyrics: [String]
    let translatedLyric:         [String]
    let padding:                 CGFloat
    /// A line was clicked.
    var onSelectLine:            (Int) -> Void = { _ in }

    func makeNSView(context: Context) -> NonScrollableScrollView {
        NonScrollableScrollView()
    }

    func updateNSView(_ view: NonScrollableScrollView, context: Context) {
        view.onSelectLine = onSelectLine
        view.apply(LyricsViewState(lyrics: lyrics, lines: lineContents(), currentIndex: currentIndex,
                                   showsTranslations: !translatedLyric.isEmpty, padding: padding))
    }

    /// Each line's text after romanization or Chinese conversion, with its translation.
    private func lineContents() -> [LyricLineContent] {
        lyrics.enumerated().map { i, lyric in
            let text = [romanizedLyrics, chineseConversionLyrics]
                .first { !$0.isEmpty && i < $0.count }?[i] ?? lyric.words
            var translation: String?
            if i < translatedLyric.count, translatedLyric[i] != lyric.words, !translatedLyric[i].isEmpty {
                translation = translatedLyric[i]
            }
            return LyricLineContent(text: text, translation: translation)
        }
    }
}
#endif
