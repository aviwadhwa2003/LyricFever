//
//  LyricCellView.swift
//  Lyric Fever
//
//  One line of the fullscreen lyrics. Entirely frame-based, to avoid the
//  NSTextField.updateConstraints → constraintsDidChangeInEngine → SwiftUI loop.
//

#if os(macOS)
import AppKit

/// The text of one line, as it should be shown.
struct LyricLineContent: Equatable {
    var text: String
    var translation: String?
    var words: [LyricWord]? = nil
}

/// Where a line is relative to the one being sung.
struct LyricLineFocus {
    enum Position { case past, current, upcoming }
    var position: Position
    /// Lines between this one and the current one (or the start, before the first line).
    var linesAway: Int
    var isLast: Bool

    init(index: Int, current: Int?, singing: Set<Int> = [], count: Int) {
        // An earlier line still finishing its words is as much in focus as the current one.
        let inFocus = index == current || singing.contains(index)
        if inFocus {
            position = .current
        } else if let current, index < current {
            position = .past
        } else {
            position = .upcoming
        }
        // Before the first line, blur ramps as if a line above it were current, so nothing jumps
        // when line 0 becomes current.
        linesAway = inFocus ? 0 : abs(index - (current ?? -1))
        isLast = index == count - 1
    }
}

final class LyricCellView: NSView {
    // translatesAutoresizingMaskIntoConstraints stays TRUE (the default) on this view and its
    // labels, so no content-size constraints reach SwiftUI's hosting view.
    private let lyricLabel = NSTextField(labelWithString: "")
    private let translationLabel = NSTextField(labelWithString: "")

    private let words = LyricCellWords()
    private var content = LyricLineContent(text: "", translation: nil)
    private var style: LyricsStyle
    private var isCurrent = false
    private var blurRadius: CGFloat = 0
    /// Measuring text is costly, and each height is asked for several times per update.
    private var measured: (width: CGFloat, height: CGFloat)?

    override var isFlipped: Bool { true }

    init(style: LyricsStyle) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        for label in [lyricLabel, translationLabel] {
            label.textColor = .white
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.usesSingleLineMode = false
            label.isSelectable = false
            addSubview(label)
        }
        translationLabel.alphaValue = style.translationOpacity
        applyFonts()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Content

    func show(_ content: LyricLineContent, style: LyricsStyle) {
        guard content != self.content else { return }
        // Showing or hiding a translation leaves the lyric, and its word highlight, alone.
        let lyricChanged = content.text != self.content.text || content.words != self.content.words
        self.content = content
        self.style = style
        measured = nil
        if lyricChanged {
            words.stop(restoring: lyricLabel, text: content.text, font: style.lyricFont)
            lyricLabel.stringValue = content.text
        }
        translationLabel.stringValue = content.translation ?? ""
        translationLabel.isHidden = content.translation == nil
        if !words.isActive { applyFonts() }
        layoutLabels()
    }

    private func applyFonts() {
        lyricLabel.font = style.lyricFont
        translationLabel.font = style.translationFont
    }

    // MARK: Focus

    /// `animated` is false when the line should simply appear as it is (new song). The
    /// current line still fades and sharpens then, so the first reveal is visible.
    func focus(_ focus: LyricLineFocus, animated: Bool, songTime: TimeInterval) {
        let becomesCurrent = focus.position == .current
        let focusChanged = becomesCurrent != isCurrent
        isCurrent = becomesCurrent

        // Only lines being sung get word layers; one that just finished keeps its own while it
        // fades out. Everything else is plain text, dimmed like any other lyric.
        words.songTime = songTime
        if becomesCurrent || (focus.position == .past && words.isBuilt) {
            words.start(words: content.words, text: content.text, on: lyricLabel, font: style.lyricFont)
        } else {
            words.stop(restoring: lyricLabel, text: content.text, font: style.lyricFont)
        }
        words.setCurrent(becomesCurrent, animated: animated)
        words.layout(over: lyricLabel, in: self, font: style.lyricFont, isCurrent: becomesCurrent,
                     animateSelection: focusChanged && animated)

        let opacity: CGFloat = focus.isLast || focus.position == .past ? 0
            : becomesCurrent ? 1 : style.upcomingOpacity
        let radius = style.blurRadius(linesAway: focus.linesAway)
        let previousRadius = blurRadius
        blurRadius = radius

        let animates = animated || becomesCurrent

        if animates && focusChanged {
            LyricAnimations.fade(self, to: opacity)
        } else if alphaValue != opacity || !animates {
            // An unchanged target leaves a fade in flight to finish.
            layer?.removeAnimation(forKey: LyricAnimations.fadeKey)
            alphaValue = opacity
        }
        if let layer {
            LyricAnimations.blur(layer, from: previousRadius, to: radius, animated: animates)
        }
    }

    // MARK: Word highlight

    var hasWordHighlight: Bool { words.isActive }

    func updateWords(time: TimeInterval) {
        words.update(time: time)
    }

    func syncPlayback(isPlaying: Bool, time: TimeInterval) {
        words.syncPlayback(isPlaying: isPlaying, time: time)
    }

    // MARK: Layout

    func height(forWidth width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let textWidth = width - 2 * style.linePadding
        guard textWidth > 0 else { return 2 * style.linePadding + style.minimumLineHeight }
        var height = LyricTextMeasure.height(content.text, font: style.lyricFont, width: textWidth)
            + 2 * style.linePadding
        if let translation = content.translation {
            height += style.translationGap
                + LyricTextMeasure.height(translation, font: style.translationFont, width: textWidth)
        }
        height = max(height, style.minimumLineHeight)
        measured = (width, height)
        return height
    }

    override func resizeSubviews(withOldSize _: NSSize) {
        layoutLabels()
    }

    private func layoutLabels() {
        let width = bounds.width - 2 * style.linePadding
        guard width > 0 else { return }
        let lyricHeight = LyricTextMeasure.height(content.text, font: style.lyricFont, width: width)
        lyricLabel.frame = NSRect(x: style.linePadding, y: style.linePadding, width: width, height: lyricHeight)
        words.layout(over: lyricLabel, in: self, font: style.lyricFont, isCurrent: isCurrent)

        guard let translation = content.translation else { return }
        translationLabel.frame = NSRect(
            x: style.linePadding, y: lyricLabel.frame.maxY + style.translationGap, width: width,
            height: LyricTextMeasure.height(translation, font: style.translationFont, width: width))
    }

    /// Vertical centre of the lyric itself. The line is anchored by this, so showing or hiding a
    /// translation leaves the lyric where it is and only moves what is below it.
    var anchorMidY: CGFloat { (lyricLabel.frame.maxY + style.linePadding) / 2 }

    // MARK: Translation tuck / untuck

    /// The translation as it was before a refresh, to animate it away if the refresh removes it.
    struct TranslationSnapshot {
        let text: String
        let frame: NSRect
    }

    func translationSnapshot() -> TranslationSnapshot? {
        guard let text = content.translation else { return nil }
        return TranslationSnapshot(text: text, frame: translationLabel.frame)
    }

    /// Animates this line's translation appearing or disappearing, once the refresh has run.
    func animateTranslationChange(from old: TranslationSnapshot?) {
        if old == nil, content.translation != nil {
            translationLabel.wantsLayer = true
            if let layer = translationLabel.layer {
                LyricAnimations.appear(layer)
            }
        } else if let old, content.translation == nil {
            let ghost = NSTextField(labelWithString: old.text)
            ghost.font = style.translationFont
            ghost.textColor = translationLabel.textColor
            ghost.maximumNumberOfLines = 0
            ghost.lineBreakMode = .byWordWrapping
            ghost.frame = old.frame
            ghost.wantsLayer = true
            // Behind the lyric, so it reads as tucking into it.
            addSubview(ghost, positioned: .below, relativeTo: lyricLabel)
            guard let layer = ghost.layer else { ghost.removeFromSuperview(); return }
            LyricAnimations.disappear(layer, opacity: style.translationOpacity) { [weak ghost] in
                ghost?.removeFromSuperview()
            }
            ghost.alphaValue = 0   // model value: stays invisible if the animation is ever dropped
        }
    }
}
#endif
