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

    /// The line just sung, which blurs along with the scroll that carries it up.
    var isOutgoing: Bool

    /// `keepsPrevious` (the portrait layout) keeps the line just before the current one on screen.
    init(index: Int, current: Int?, singing: Set<Int> = [], count: Int, keepsPrevious: Bool = false) {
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
        isOutgoing = !inFocus && current.map { index == $0 - 1 } == true
        if keepsPrevious, isOutgoing {
            // Dimmed like an upcoming line, and blurred well past the next lyric.
            position = .upcoming
            linesAway = 3
        }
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
        guard content != self.content || style.scale != self.style.scale else { return }
        // Showing or hiding a translation leaves the lyric, and its word highlight, alone.
        let lyricChanged = content.text != self.content.text || content.words != self.content.words
            || style.scale != self.style.scale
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

    /// `animated` is false when the line should simply appear as it is (new song, resize). The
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
            LyricAnimations.blur(layer, from: previousRadius, to: radius, animated: animates,
                                 withScroll: focus.isOutgoing)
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

    /// The top of the line's last row of text (its translation if it has one, else the lyric). The
    /// portrait layout keeps only this row of the previous lyric on screen: how tall a lyric is
    /// isn't known (it wraps, and may carry a translation), so it shows one row of it.
    var lastRowTop: CGFloat {
        let label = content.translation == nil ? lyricLabel : translationLabel
        let font = content.translation == nil ? style.lyricFont : style.translationFont
        let row = Self.rowHeight(of: font)
        let height = LyricTextMeasure.labelHeight(label.stringValue, font: font, width: label.frame.width)
        return label.frame.minY + CGFloat(max(1, Int((height / row).rounded())) - 1) * row
    }

    private static func rowHeight(of font: NSFont) -> CGFloat {
        LyricTextMeasure.labelHeight("Ag", font: font, width: 10_000)
    }

    /// How far a line's top sits below the top of the previous lyric's last row: that row and the
    /// padding under it.
    static func portraitRowLead(style: LyricsStyle) -> CGFloat {
        style.linePadding + 2 + rowHeight(of: style.lyricFont)
    }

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
                LyricAnimations.appear(layer, scale: style.scale)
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
            LyricAnimations.disappear(layer, opacity: style.translationOpacity, scale: style.scale) { [weak ghost] in
                ghost?.removeFromSuperview()
            }
            ghost.alphaValue = 0   // model value: stays invisible if the animation is ever dropped
        }
    }
}
#endif
