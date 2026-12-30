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
    let isPlaying:               Bool
    /// The live song position in ms, read each display frame to drive the word highlight.
    let currentTimeMS:           @MainActor () -> TimeInterval
    /// Size of the lyrics relative to the size they were designed at (1 = 51pt lines).
    var scale:                   CGFloat = 1
    /// See `NonScrollableScrollView.topAnchorOffset`.
    var topAnchorOffset:         CGFloat? = nil

    /// What is on screen, to compare the next update against.
    struct Shown {
        var lyrics: [LyricLine] = []
        var lines: [LyricLineContent] = []
        var timing = LyricLineTiming(lyrics: [], playerIndex: nil, time: 0)
        var showsTranslations = false
        var scale: CGFloat = 1
        var topAnchorOffset: CGFloat?
    }

    @MainActor final class Coordinator {
        var shown = Shown()
        /// The latest inputs, for the display link to re-evaluate as time passes.
        var inputs: LyricsNSScrollView?
        var driver: LyricWordHighlightDriver?
        /// Set by a new song, until the first scroll after it.
        var needsPrePosition = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NonScrollableScrollView {
        let view = NonScrollableScrollView()
        view.becomeCurrent()
        let coordinator = context.coordinator
        coordinator.driver = LyricWordHighlightDriver(view: view) { [weak coordinator, weak view] in
            guard let coordinator, let view else { return }
            Self.tick(view, coordinator)
        }
        return view
    }

    // The display link retains its target, so it has to be stopped explicitly.
    static func dismantleNSView(_: NonScrollableScrollView, coordinator: Coordinator) {
        coordinator.driver?.stop()
        coordinator.driver = nil
    }

    func updateNSView(_ view: NonScrollableScrollView, context: Context) {
        update(view, context.coordinator)
    }

    /// One display frame: moves on if time alone changed which lines are active (an early
    /// advance, or an overlapping line finishing), then advances the highlights.
    private static func tick(_ view: NonScrollableScrollView, _ coordinator: Coordinator) {
        guard let inputs = coordinator.inputs else { return }
        let time = inputs.currentTimeMS()
        let timing = LyricLineTiming(lyrics: inputs.lyrics, playerIndex: inputs.currentIndex, time: time)
        if timing != coordinator.shown.timing {
            inputs.update(view, coordinator)
        }
        for i in coordinator.shown.timing.singing where view.lyricsView.lines.indices.contains(i) {
            view.lyricsView.lines[i].updateWords(time: time)
        }
    }

    private func update(_ view: NonScrollableScrollView, _ coordinator: Coordinator) {
        coordinator.inputs = self
        let old = coordinator.shown
        let songTime = currentTimeMS()
        let timing = LyricLineTiming(lyrics: lyrics, playerIndex: currentIndex, time: songTime)
        var new = Shown(lyrics: lyrics, lines: lineContents(), timing: timing,
                        showsTranslations: !translatedLyric.isEmpty, scale: scale,
                        topAnchorOffset: topAnchorOffset)

        let newSong = new.lyrics != old.lyrics
        let resized = abs(new.scale - old.scale) > 0.0001
        if !resized { new.scale = old.scale }
        let textChanged = new.lines != old.lines
        /// Lyrics replaced while others were showing (a search result swapped in): keep the
        /// lines and the scroll position so the swap isn't visible.
        let hotSwap = newSong && !old.lyrics.isEmpty && !new.lyrics.isEmpty
        let indexChanged = new.timing.current != old.timing.current
        let anchorChanged = new.timing.anchor != old.timing.anchor
        /// The first line became current, or the view opened mid-song.
        let started = old.timing.current == nil && new.timing.current != nil
        let needsRefresh = newSong || resized || textChanged || new.timing != old.timing
        coordinator.shown = new

        view.style.scale = new.scale
        view.topAnchorOffset = topAnchorOffset
        // The portrait pane reaches further up once its place in the window is known: put the
        // lines where they belong at once, not by gliding there.
        let paneMoved = old.topAnchorOffset != nil && new.topAnchorOffset != old.topAnchorOffset
        view.lyricsView.verticalPadding = padding

        // Only translations toggling: remember where everything is, to animate from.
        let translationsToggled = !newSong && !resized && !indexChanged
            && new.showsTranslations != old.showsTranslations
        let before = translationsToggled ? view.translationSnapshot() : nil

        if newSong {
            // A swap has no current line until the player reports one; stay put meanwhile.
            coordinator.needsPrePosition = !hotSwap
            if hotSwap {
                view.lyricsView.resizeLines(count: new.lines.count, style: view.style)
            } else {
                view.lyricsView.replaceLines(count: new.lines.count, style: view.style)
            }
        }
        if needsRefresh {
            let animated = !newSong && !started && !resized
            for (i, (line, content)) in zip(view.lyricsView.lines, new.lines).enumerated() {
                line.show(content, style: view.style)
                line.focus(LyricLineFocus(index: i, current: new.timing.current,
                                          singing: new.timing.singing, count: new.lines.count,
                                          keepsPrevious: topAnchorOffset != nil),
                           animated: animated, songTime: songTime)
            }
            view.lyricsView.needsLayout = true
        }
        // The display link runs only while a line with a highlight is playing.
        view.lyricsView.lines.forEach { $0.syncPlayback(isPlaying: isPlaying, time: songTime) }
        let singing = new.timing.singing.filter(view.lyricsView.lines.indices.contains)
            .map { view.lyricsView.lines[$0] }
        let runs = isPlaying && singing.contains { $0.hasWordHighlight }
        coordinator.driver?.isPaused = !runs
        if !runs {
            singing.forEach { $0.updateWords(time: songTime) }
        }
        view.syncDocumentFrame()

        // A change of layout alone is corrected before AppKit draws, so there is no visible jump.
        let movedToNewLine = (indexChanged && new.timing.current != nil)
            || (anchorChanged && new.timing.anchor != nil)
        if needsRefresh, !movedToNewLine, !newSong {
            view.lyricsView.layoutSubtreeIfNeeded()
            if let index = new.timing.anchor {
                view.center(onLine: index, animated: false)
            }
            // Before the first line, the first line is the anchor.
            if let before {
                view.animateTranslations(from: before, anchor: new.timing.anchor ?? 0)
            }
        }
        // A swap on the same line: lay the new lines out before anything is drawn.
        if hotSwap, !indexChanged, let index = new.timing.anchor {
            view.lyricsView.layoutSubtreeIfNeeded()
            view.center(onLine: index, animated: false)
        }

        if paneMoved, new.timing.current == nil, !new.lines.isEmpty {
            coordinator.needsPrePosition = true
        }

        // Scroll after layout has settled.
        DispatchQueue.main.async { [anchor = new.timing.anchor, coordinator] in
            view.syncDocumentFrame()   // again, now that the real dimensions are known
            if let anchor {
                coordinator.needsPrePosition = false
                // Jump straight there when the lyrics just arrived or we start far down the song:
                // animating from the top would send every line up the screen.
                view.center(onLine: anchor, animated: !(newSong || paneMoved || (started && anchor > 1)))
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
            return LyricLineContent(text: text, translation: translation, words: lyric.wordTimings)
        }
    }
}
#endif
