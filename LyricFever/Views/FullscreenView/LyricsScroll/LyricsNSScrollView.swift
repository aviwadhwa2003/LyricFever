//
//  LyricsNSScrollView.swift
//  Lyric Fever
//
//  Custom AppKit lyrics list for the fullscreen view: works out what changed since the last
//  update, and refreshes, scrolls or animates to suit.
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
    /// Size of the lyrics relative to the size they were designed at (1 = 51pt lines).
    var scale:                   CGFloat = 1

    /// What is on screen, to compare the next update against.
    struct Shown {
        var lyrics: [LyricLine] = []
        var lines: [LyricLineContent] = []
        var currentIndex: Int?
        var showsTranslations = false
        var scale: CGFloat = 1
    }

    final class Coordinator {
        var shown = Shown()
        /// Set by a new song, until the first scroll after it.
        var needsPrePosition = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NonScrollableScrollView {
        let view = NonScrollableScrollView()
        view.becomeCurrent()
        return view
    }

    func updateNSView(_ view: NonScrollableScrollView, context: Context) {
        let coordinator = context.coordinator
        let old = coordinator.shown
        var new = Shown(lyrics: lyrics, lines: lineContents(), currentIndex: currentIndex,
                        showsTranslations: !translatedLyric.isEmpty, scale: scale)

        let newSong = new.lyrics != old.lyrics
        let resized = abs(new.scale - old.scale) > 0.0001
        if !resized { new.scale = old.scale }
        let textChanged = new.lines != old.lines
        let indexChanged = new.currentIndex != old.currentIndex
        /// The first line became current, or the view opened mid-song.
        let started = old.currentIndex == nil && new.currentIndex != nil
        let needsRefresh = newSong || resized || textChanged || indexChanged
        coordinator.shown = new

        view.style.scale = new.scale
        view.lyricsView.verticalPadding = padding

        // Only translations toggling: remember where everything is, to animate from.
        let translationsToggled = !newSong && !resized && !indexChanged
            && new.showsTranslations != old.showsTranslations
        let before = translationsToggled ? view.translationSnapshot() : nil

        if newSong {
            coordinator.needsPrePosition = true
            view.lyricsView.replaceLines(count: new.lines.count, style: view.style)
        }
        if needsRefresh {
            let animated = !newSong && !started && !resized
            for (i, (line, content)) in zip(view.lyricsView.lines, new.lines).enumerated() {
                line.show(content, style: view.style)
                line.focus(LyricLineFocus(index: i, current: new.currentIndex, count: new.lines.count),
                           animated: animated)
            }
            view.lyricsView.needsLayout = true
        }
        view.syncDocumentFrame()

        // A change of layout alone is corrected before AppKit draws, so there is no visible jump.
        let movedToNewLine = indexChanged && new.currentIndex != nil
        if needsRefresh, !movedToNewLine, !newSong {
            view.lyricsView.layoutSubtreeIfNeeded()
            if let index = new.currentIndex {
                view.center(onLine: index, animated: false)
            }
            // Before the first line, the first line is the anchor.
            if let before {
                view.animateTranslations(from: before, anchor: new.currentIndex ?? 0)
            }
        }

        // Scroll after layout has settled.
        DispatchQueue.main.async { [currentIndex, coordinator] in
            view.syncDocumentFrame()   // again, now that the real dimensions are known
            if let currentIndex {
                coordinator.needsPrePosition = false
                // Jump straight there when the lyrics just arrived or we start far down the song:
                // animating from the top would send every line up the screen.
                view.center(onLine: currentIndex, animated: !(newSong || (started && currentIndex > 1)))
            } else if coordinator.needsPrePosition, !view.lyricsView.lines.isEmpty {
                // New song, nothing sung yet: rest the first line where it will be when it starts.
                view.layoutSubtreeIfNeeded()
                view.syncDocumentFrame()
                guard view.contentView.bounds.width > view.style.trailingInset else { return }
                coordinator.needsPrePosition = false
                view.center(onLine: 0, animated: false)
            }
        }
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
