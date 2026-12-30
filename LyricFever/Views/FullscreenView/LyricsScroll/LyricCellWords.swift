//
//  LyricCellWords.swift
//  Lyric Fever
//
//  The word-by-word highlight of one line: LyricsX's line renderer laid over the cell's label.
//  The label's own text turns transparent and keeps sizing the row; the layers draw the words,
//  the sung sweep and the syllable lift, and are advanced from the song position.
//

#if os(macOS)
import AppKit

@MainActor
final class LyricCellWords {
    private var highlight: LyricWordHighlight?
    private var host: LyricWordSyncHost?
    private var isPlaying = true
    var songTime: TimeInterval = 0

    var isActive: Bool { highlight != nil }
    var isBuilt: Bool { host != nil }

    /// Gives the line a highlight if `words` can be lined up with the label's text.
    func start(words: [LyricWord]?, text: String, on label: NSTextField, font: NSFont) {
        guard highlight == nil,
              let new = LyricWordHighlight(wordTimings: words, fullText: text, displayedText: text),
              new.synchronizedTiming() != nil else { return }
        highlight = new
        label.attributedStringValue = new.baseAttributedString(font: font, alignment: label.alignment)
    }

    /// Back to the plain label.
    func stop(restoring label: NSTextField, text: String, font: NSFont) {
        host?.removeFromSuperview()
        host = nil
        guard highlight != nil else { return }
        highlight = nil
        label.stringValue = text
        label.font = font
        label.textColor = .white
    }

    /// Builds the layers over `label`, or rebuilds them for a new width. Nothing can be built
    /// until the label has a width; the next layout tries again.
    func layout(over label: NSTextField, in view: NSView, font: NSFont,
                isCurrent: Bool, animateSelection: Bool = false) {
        guard let highlight, label.frame.width > 0 else { return }
        if let host, host.layoutWidth == label.frame.width {
            host.frame = label.frame
            return
        }
        host?.removeFromSuperview()
        host = nil
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let new = LyricWordSyncHost(highlight: highlight, isAnnotation: false, font: font,
                                          alignment: label.alignment, width: label.frame.width,
                                          contentsScale: scale) else { return }
        new.frame = label.frame
        view.addSubview(new, positioned: .above, relativeTo: label)
        new.useCellDimmingForDeselectedLine()
        // A line that has just become current starts looking like the plain, dimmed label it
        // replaces and eases into its selected colours as the cell brightens.
        new.setHighlighted(isCurrent, animated: animateSelection && isCurrent)
        new.update(songTimeMS: songTime, isPlaying: isPlaying)
        host = new
    }

    /// A line that stops being current fades its sweep out; one that becomes current again
    /// (a seek back) starts from an empty sweep.
    func setCurrent(_ isCurrent: Bool, animated: Bool) {
        guard let host, host.isHighlighted != isCurrent else { return }
        host.setHighlighted(isCurrent, animated: animated)
    }

    /// Called every display frame while the line is playing.
    func update(time: TimeInterval) {
        songTime = time
        host?.update(songTimeMS: time, isPlaying: isPlaying)
    }

    /// On a pause, or a seek while paused, renders one frame so the line shows where the song is
    /// (and the layers stop their own sweep clock).
    func syncPlayback(isPlaying: Bool, time: TimeInterval) {
        let changed = isPlaying != self.isPlaying
        self.isPlaying = isPlaying
        songTime = time
        if !isPlaying || changed {
            host?.update(songTimeMS: time, isPlaying: isPlaying)
        }
    }
}
#endif
