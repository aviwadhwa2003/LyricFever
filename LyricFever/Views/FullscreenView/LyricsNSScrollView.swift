//
//  LyricsNSScrollView.swift
//  Lyric Fever
//
//  Custom AppKit lyrics list for the fullscreen view.
//  Uses entirely frame-based layout for NSTextFields to avoid the
//  NSTextField.updateConstraints → constraintsDidChangeInEngine → SwiftUI loop.
//

#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Constants / font helpers

// Sizes measured against Apple Music fullscreen lyrics on a 1512pt-wide display:
// wrapped-line pitch 60pt (Apple) vs 46.5pt (was 40pt font) => ~1.28x. Column runs close to the right edge.
// Everything below is multiplied by the view's scale (1 at the size those measurements were
// taken at), so the lyrics grow and shrink with the window. Set via `setLyricScale`.
private var lyricScale: CGFloat = 1
private var primaryFont     = NSFont.boldSystemFont(ofSize: 51)
private var translationFont = NSFont.systemFont(ofSize: 33, weight: .semibold)
private var annotationFont  = NSFont.boldSystemFont(ofSize: 51 * 0.58)
private var cellPad:     CGFloat = 26
private var labelGap:    CGFloat = 3
private var trailInset:  CGFloat = 50

private func setLyricScale(_ scale: CGFloat) {
    lyricScale = scale
    primaryFont     = NSFont.boldSystemFont(ofSize: 51 * scale)
    translationFont = NSFont.systemFont(ofSize: 33 * scale, weight: .semibold)
    annotationFont  = NSFont.boldSystemFont(ofSize: 51 * scale * 0.58)
    cellPad    = 26 * scale
    labelGap   = 3 * scale
    trailInset = 50 * scale
}

/// Height of a single wrapped text block at a given width.
/// Builds a from-scratch TextKit stack for `text` laid out in `font`, constrained to `width`,
/// with zero line-fragment padding. Shared by textHeight and wordRect so the cell's own row
/// height and each word's overlay position always agree on exactly how this text wraps --
/// using two different layout APIs (e.g. NSString.boundingRect vs NSLayoutManager) here could
/// each place line breaks or line heights ever so slightly differently, and the resulting
/// mismatch between the document's assumed height and where a word-synced line's overlays
/// actually land was a real, visible jump when a new line scrolled into place.
private func makeTextLayout(_ text: String, font: NSFont, width: CGFloat,
                            alignment: NSTextAlignment = .natural) -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
    let layoutManager = NSLayoutManager()
    storage.addLayoutManager(layoutManager)
    // NSTextField insets its text 2pt per side, so it wraps 4pt narrower than its frame. Match
    // that, or heights and word positions disagree with how the plain label actually wraps.
    let container = NSTextContainer(size: NSSize(width: max(width - 4, 1), height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layoutManager.addTextContainer(container)
    // Callers must keep `storage` alive (even if unused directly) for as long as they use
    // layoutManager/container: NSLayoutManager only holds an unretained back-pointer to its
    // text storage, so with nothing else referencing it, it would be deallocated the moment
    // this function returns, leaving layoutManager operating on dead storage.
    return (storage, layoutManager, container)
}

private func textHeight(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
    guard width > 0 else { return ceil(font.pointSize * 1.4) }
    let (_storage, layoutManager, container) = makeTextLayout(text, font: font, width: width)
    _ = _storage   // see makeTextLayout: keeps the layout stack alive for this call
    let glyphRange = layoutManager.glyphRange(for: container)   // force layout
    let usedRect = layoutManager.usedRect(for: container)
    // The label draws only the rows that fit fully in its frame, and gives every row the font's
    // full line height. TextKit's rect for the last row can be a few points shorter than that
    // (a final row like "문에" measured 52.5 against 60), so a wrapped line measured from usedRect
    // alone came out too short for its label, which then left the last row out entirely.
    var lastRowTop: CGFloat = 0
    if glyphRange.length > 0 {
        let lastGlyph = glyphRange.location + glyphRange.length - 1
        lastRowTop = layoutManager.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil).minY
    }
    let fullRowHeight = ceil(layoutManager.defaultLineHeight(for: font))
    // 2pt of slack: the label's own rounding can come out a point or two taller still.
    return max(ceil(usedRect.height), ceil(lastRowTop + fullRowHeight), ceil(font.pointSize * 1.2)) + 2
}

/// [word-sync] Locates `range` (character offsets into `text`) as a rect within `text` as it
/// actually lays out in `font`, constrained to `width` -- using real TextKit layout, so this
/// correctly finds a word on whichever wrapped row it lands on, not just an unwrapped first
/// line. A plain string-width measurement can only ever answer for text that fits on one row,
/// which is the minority of lyric lines at this font size -- that was the earlier bug where
/// the overlay essentially never appeared (just the dim-then-white snap underneath, with no
/// sweep, reading as a flicker).
private func wordRect(for range: Range<Int>, in text: String, font: NSFont, width: CGFloat,
                      alignment: NSTextAlignment) -> NSRect? {
    guard width > 0,
          let lowerIdx = text.index(text.startIndex, offsetBy: range.lowerBound, limitedBy: text.endIndex),
          let upperIdx = text.index(text.startIndex, offsetBy: range.upperBound, limitedBy: text.endIndex),
          lowerIdx < upperIdx
    else { return nil }

    let (_storage, layoutManager, container) = makeTextLayout(text, font: font, width: width, alignment: alignment)
    _ = _storage   // see makeTextLayout: keeps the layout stack alive for this call

    let nsRange = NSRange(lowerIdx..<upperIdx, in: text)
    let glyphRange = layoutManager.glyphRange(forCharacterRange: nsRange, actualCharacterRange: nil)
    guard glyphRange.length > 0 else { return nil }

    // boundingRect(forGlyphRange:in:) only spans the glyphs' own ink bounds -- fine for
    // horizontal extent, but for a short word with no ascender/descender (e.g. "my", "a", all
    // x-height), that's much shorter than the row's actual line height. Sizing the overlay to
    // that shrunk-down height clipped the glyph down to a squished sliver with a gap after it
    // where the rest of its allotted width went unused. Use the real line fragment rect for
    // height/vertical position instead -- consistent across every word on the row regardless
    // of which letters it happens to contain -- and keep the ink bounds only for horizontal
    // extent, which is accurate already.
    let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
    let glyphBounds = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
    return NSRect(x: glyphBounds.minX, y: lineRect.minY, width: glyphBounds.width, height: lineRect.height)
}

/// [word-sync] A word too long for the space left on its row (typical for CJK, which wraps
/// between characters) breaks across two or more rows. One overlay can't cover that: its rect
/// is the union of both rows, so it was drawn at the left edge of the first row, on top of the
/// line's first words. Splits such a span into one piece per row, sharing the word's time
/// by character count so the sweep carries on from the end of one row to the start of the next.
private func splitAcrossRows(_ span: LyricWordHighlight.WordSpan, in text: String, font: NSFont,
                             width: CGFloat, alignment: NSTextAlignment) -> [LyricWordHighlight.WordSpan] {
    guard width > 0,
          let lowerIdx = text.index(text.startIndex, offsetBy: span.charRange.lowerBound, limitedBy: text.endIndex),
          let upperIdx = text.index(text.startIndex, offsetBy: span.charRange.upperBound, limitedBy: text.endIndex),
          lowerIdx < upperIdx
    else { return [span] }

    let (_storage, layoutManager, container) = makeTextLayout(text, font: font, width: width, alignment: alignment)
    _ = _storage
    let nsRange = NSRange(lowerIdx..<upperIdx, in: text)
    let glyphRange = layoutManager.glyphRange(forCharacterRange: nsRange, actualCharacterRange: nil)
    guard glyphRange.length > 0 else { return [span] }

    var pieces: [NSRange] = []     // character ranges (UTF-16) of each row's part of the word
    layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, _, _, lineGlyphs, _ in
        let part = NSIntersectionRange(lineGlyphs, glyphRange)
        guard part.length > 0 else { return }
        let chars = layoutManager.characterRange(forGlyphRange: part, actualGlyphRange: nil)
        pieces.append(NSIntersectionRange(chars, nsRange))
    }
    guard pieces.count > 1 else { return [span] }

    let total = Double(pieces.reduce(0) { $0 + $1.length })
    var elapsed = 0.0
    var result: [LyricWordHighlight.WordSpan] = []
    var charCursor = span.charRange.lowerBound
    for piece in pieces {
        guard let r = Range(piece, in: text) else { return [span] }
        let count = text.distance(from: r.lowerBound, to: r.upperBound)
        let share = Double(piece.length) / total
        result.append(LyricWordHighlight.WordSpan(text: String(text[r]),
                                                  charRange: charCursor..<(charCursor + count),
                                                  startTimeMS: span.startTimeMS + elapsed * span.durationMS,
                                                  durationMS: share * span.durationMS))
        elapsed += share
        charCursor += count
    }
    return result
}

/// Total height for one lyric cell at the given cell width.
private func rowHeight(primary: String, translation: String?,
                        annotation: String? = nil, cellWidth: CGFloat) -> CGFloat {
    let textW = cellWidth - 2 * cellPad
    guard textW > 0 else { return cellPad * 2 + 50 * lyricScale }
    var h = textHeight(primary, font: primaryFont, width: textW) + 2 * cellPad
    if let t = translation, !t.isEmpty {
        h += textHeight(t, font: translationFont, width: textW) + labelGap
    }
    if let a = annotation, !a.isEmpty {
        h += textHeight(a, font: annotationFont, width: textW) + labelGap
    }
    return max(h, 50 * lyricScale)
}

/// [word-sync] A plain NSView defaults to non-flipped (Y increases upward), which inverts any
/// direct CALayer `.transform` translation relative to the rest of this file's flipped
/// (Y-down) convention (LyricCellView, primaryLabel's frame math, the stagger animation on
/// the cell's own flipped layer). Used for each word overlay's container, whose lift
/// animation is a direct layer transform -- without this, "down" and "up" come out swapped.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Lyric cell view (fully frame-based — NO Auto Layout on labels)

class LyricCellView: NSView {
    // translatesAutoresizingMaskIntoConstraints stays TRUE (the default).
    // This prevents NSTextField from creating internal "content size" constraints
    // whose constant changes would propagate to SwiftUI's hosting view and loop.
    let primaryLabel     = NSTextField(labelWithString: "")
    let translationLabel = NSTextField(labelWithString: "")
    let annotationLabel  = NSTextField(labelWithString: "")

    /// Whether the current annotation (if any) sits above or below the main lyric text.
    /// nil when there's no bracket-derived annotation for this line.
    private(set) var annotationPosition: AnnotationPosition? = nil

    private var lastIsCurrentLine: Bool = false
    private var lastBlurRadius:    CGFloat = 0.0

    // [word-sync] Set only for the active line when the provider supplied word timings (see LyricWordHighlight.swift).
    private var wordHighlight: LyricWordHighlight?
    /// [word-sync] Same, for the bracketed aside when it's split out into annotationLabel.
    private var annotationHighlight: LyricWordHighlight?
    private var lastHighlightSignature: Int?
    var hasWordHighlight: Bool { wordHighlight != nil || annotationHighlight != nil }

    /// [word-sync] Every word of a word-synced current line gets its own persistent overlay
    /// (grey "not yet sung" copy + a white copy revealed by a growing mask), each with its lift
    /// and sweep animations scheduled ONCE, up front, with their real absolute start time (see
    /// setupWordOverlays) -- not applied via a plain property set plus a separately-triggered
    /// animation later. Core Animation's own fill mode is what correctly shows "not started yet"
    /// (holding at the lift's low starting position) and "already finished" (settled, fully
    /// revealed) for every word without this cell needing to poll/update anything per frame.
    private var wordOverlays: [NSView] = []
    /// [word-sync] The displayed texts the current overlays were built for, so a refresh that
    /// doesn't actually change this line's content can tell it doesn't need to rebuild them.
    private var wordOverlaysBuiltForText: [String]?
    /// Settled lift of a normal word (measured off Apple Music: ~6px at 2x).
    private static var wordLiftOffset: CGFloat { 3.0 * lyricScale }
    /// Per-letter emphasis for held words (see `LyricWordHighlight.WordSpan.isHeld`), measured
    /// frame by frame off Apple Music: each letter springs up and swells on its own delay, then
    /// settles back a little. One underdamped spring (mass 1, stiffness 25, damping 3: zeta 0.3,
    /// first peak 0.66s, ~37% overshoot) fits Apple's letter lift to within a pixel. It settles
    /// ~3.3pt up and ~4% larger, peaking at ~4.5pt and ~5.5%.
    private static var emphasisLift: CGFloat { 3.3 * lyricScale }
    private static let emphasisScale: CGFloat = 1.04
    private static let emphasisSpringStiffness: CGFloat = 25
    private static let emphasisSpringDamping: CGFloat = 3
    /// Delay before the first letter starts rising, after the word starts being sung.
    private static let emphasisFirstLetterDelay: TimeInterval = 0.13
    /// The first letter's start to the last letter's start. Apple's was ~0.38s for both a
    /// five-letter and a three-letter word, so the pitch between letters is this divided by the
    /// gaps, and a word too short for it gets half its own duration instead.
    private static let emphasisStaggerSpan: TimeInterval = 0.38
    private static let emphasisStaggerSpanMaxFraction: Double = 0.5
    private static let focusFadeDuration: TimeInterval = 0.4
    /// [word-sync] Whether playback is running, and the song position the overlays were last
    /// frozen at while it wasn't. Core Animation keeps its own clock, so pausing the song
    /// doesn't stop the word animations by itself.
    private var isPlaying = true
    private var frozenAtSongMS: TimeInterval?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        for label in [primaryLabel, translationLabel, annotationLabel] {
            label.isBezeled      = false
            label.drawsBackground = false
            label.isEditable     = false
            label.isSelectable   = false
            label.textColor      = .white
            label.maximumNumberOfLines = 0
            label.lineBreakMode  = .byWordWrapping
            label.usesSingleLineMode = false
            // Do NOT set translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        primaryLabel.font     = primaryFont
        translationLabel.font = translationFont
        // Clearly secondary to the lyric: ~65% of its size, at 70% white (the cell's own alpha
        // still dims it further on inactive lines).
        translationLabel.alphaValue = 0.7
        annotationLabel.font = annotationFont
        // No fixed alpha here: NSView alpha compounds with the cell's own alphaValue, so a
        // fixed dimming here made the annotation visibly duller than the main text even
        // while the cell itself was fully active (alphaValue 1.0). Match primaryLabel and
        // let the cell-level active/inactive alpha be the only thing that dims it.
        annotationLabel.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Re-reads the (scaled) fonts and lays the labels out again.
    func applyScale() {
        primaryLabel.font     = primaryFont
        translationLabel.font = translationFont
        annotationLabel.font  = annotationFont
        // The word overlays are positioned and sized in points: rebuild them at the new size.
        discardWordOverlays()
        layoutLabels()
    }

    override func resizeSubviews(withOldSize _: NSSize) {
        layoutLabels()
    }

    func layoutLabels() {
        let textW = bounds.width - 2 * cellPad
        guard textW > 0 else { return }
        var y = cellPad

        let showAnnotation = !annotationLabel.isHidden && !annotationLabel.stringValue.isEmpty

        if showAnnotation, annotationPosition == .above {
            let ah = textHeight(annotationLabel.stringValue, font: annotationFont, width: textW)
            annotationLabel.frame = NSRect(x: cellPad, y: y, width: textW, height: ah)
            y += ah + labelGap
        }

        let ph = textHeight(primaryLabel.stringValue, font: primaryFont, width: textW)
        primaryLabel.frame = NSRect(x: cellPad, y: y, width: textW, height: ph)
        y += ph

        if !translationLabel.isHidden, !translationLabel.stringValue.isEmpty {
            y += labelGap
            let th = textHeight(translationLabel.stringValue, font: translationFont, width: textW)
            translationLabel.frame = NSRect(x: cellPad, y: y, width: textW, height: th)
            y += th
        }

        if showAnnotation, annotationPosition == .below {
            y += labelGap
            let ah = textHeight(annotationLabel.stringValue, font: annotationFont, width: textW)
            annotationLabel.frame = NSRect(x: cellPad, y: y, width: textW, height: ah)
        }
    }

    /// [word-sync] Builds one persistent overlay pair per word in `wordHighlight`, positioned
    /// over `label` -- called once
    /// when this cell becomes the current word-synced line, not lazily per word. Both the lift
    /// and the mask sweep are scheduled right here as native Core Animation animations with
    /// each word's real absolute start time (converted from song-position milliseconds to
    /// CACurrentMediaTime() using `nowSongMS`, this cell's song position as of right now) --
    /// not a plain property set now plus a separately-triggered animation later. That split
    /// turned out unreliable (the plain property set apparently wasn't consistently taking
    /// effect before the layer was fully realized), where this way Core Animation's own fill
    /// mode is simply what decides what a not-yet-started or already-finished word looks like,
    /// for every word, with nothing left for this cell to poll or update per frame.
    private func setupWordOverlays(wordHighlight: LyricWordHighlight, over label: NSTextField,
                                   font: NSFont, nowSongMS: TimeInterval, fadeIn: Bool) {
        let textW = bounds.width - 2 * cellPad
        guard textW > 0 else { return }

        let nowMediaTime = CACurrentMediaTime()
        frozenAtSongMS = isPlaying ? nil : nowSongMS

        let spans = wordHighlight.wordSpans.flatMap {
            splitAcrossRows($0, in: wordHighlight.displayedText, font: font, width: textW, alignment: label.alignment)
        }
        for span in spans {
            guard let rect = wordRect(for: span.charRange, in: wordHighlight.displayedText, font: font,
                                      width: textW, alignment: label.alignment)
            else { continue }   // only a genuinely empty/invalid range at this point

            let container = FlippedView(frame: NSRect(x: label.frame.minX + rect.minX,
                                                   y: label.frame.minY + rect.minY,
                                                   width: rect.width, height: rect.height))
            container.wantsLayer = true
            addSubview(container)
            if !isPlaying {
                // Hold this word (and its sublayers' animations) at the instant they were
                // scheduled against, i.e. exactly how it looks at nowSongMS.
                container.layer?.speed = 0
                container.layer?.timeOffset = nowMediaTime
            }

            let wordBeginMediaTime = nowMediaTime + (span.startTimeMS - nowSongMS) / 1000.0

            // Held words animate letter by letter instead of as one unit.
            if span.isHeld,
               setupEmphasizedWord(span: span, container: container, wordRect: rect,
                                   displayedText: wordHighlight.displayedText, font: font, textW: textW,
                                   alignment: label.alignment, wordBeginMediaTime: wordBeginMediaTime,
                                   fadeIn: fadeIn) {
                wordOverlays.append(container)
                continue
            }

            let grey = NSTextField(labelWithString: span.text)
            configureWordLabel(grey, font: font)
            grey.textColor = .white
            grey.wantsLayer = true
            grey.alphaValue = LyricWordHighlight.unsungAlpha
            grey.frame = NSRect(origin: .zero, size: rect.size)
            container.addSubview(grey)
            if fadeIn {
                // The cell takes a moment to brighten as the line takes focus. Dimming to
                // unsung over the same time keeps the line from visibly darkening first.
                let dim = CABasicAnimation(keyPath: "opacity")
                dim.fromValue = 1.0
                dim.toValue = LyricWordHighlight.unsungAlpha
                dim.duration = Self.focusFadeDuration
                dim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                grey.layer?.add(dim, forKey: "unsungDim")
            }

            let white = NSTextField(labelWithString: span.text)
            configureWordLabel(white, font: font)
            white.textColor = .white
            white.frame = NSRect(origin: .zero, size: rect.size)
            white.wantsLayer = true
            container.addSubview(white)

            // A soft-edged gradient band that slides across a FIXED-width mask, rather than a
            // hard-edged solid fill growing in width. The band's width (in points) stays
            // constant regardless of the word's own width, and it's defined to fully exit the
            // visible [0,1] range by the time the sweep finishes -- so the soft edge only ever
            // appears at the live transition, never left behind as a permanent fade on an
            // already-fully-revealed word (locations stay within the layer's own bounds since
            // CAGradientLayer extends the first/last color beyond the first/last stop, so a
            // stop outside [0,1] just means that color fills the rest of the visible layer).
            let featherPoints: CGFloat = 10 * lyricScale
            let featherFrac = min(0.4, featherPoints / max(rect.width, 1))
            let mask = CAGradientLayer()
            mask.colors = [NSColor.white.cgColor, NSColor.clear.cgColor]
            mask.locations = [-featherFrac as NSNumber, 0 as NSNumber]
            mask.startPoint = CGPoint(x: 0, y: 0.5)
            mask.endPoint = CGPoint(x: 1, y: 0.5)
            mask.anchorPoint = .zero
            mask.bounds = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
            white.layer?.mask = mask

            // Lift into place once, right as this word starts being sung (traced live off Apple
            // Music's own fullscreen lyrics: a `transform` spring per word, not one for the
            // whole line). Mass 1 / stiffness 14 / damping 7 -- dampingRatio ~0.94, settles in
            // ~2.3s, much floatier than the line-scroll spring (mass 1/stiffness 100/damping 18).
            let lift = CASpringAnimation(keyPath: "transform.translation.y")
            lift.mass = 1
            lift.stiffness = 14
            lift.damping = 7
            lift.initialVelocity = 0
            lift.fromValue = 0.0
            lift.toValue = -Self.wordLiftOffset
            lift.beginTime = wordBeginMediaTime
            lift.duration = lift.settlingDuration
            lift.fillMode = .both
            lift.isRemovedOnCompletion = false
            container.layer?.add(lift, forKey: "wordLift")

            // Sweep left-to-right over the word's own real sung duration, linear -- the soft
            // band's two stops move together (constant gap = featherFrac), matching Apple's own
            // bounds.size/position.x reveal in spirit (a literal sweep through the glyph
            // shapes) but with a softened boundary instead of a hard cutoff.
            let sweep = CABasicAnimation(keyPath: "locations")
            sweep.fromValue = [-featherFrac, 0] as [NSNumber]
            sweep.toValue = [1, 1 + featherFrac] as [NSNumber]
            sweep.beginTime = wordBeginMediaTime
            sweep.duration = max(span.durationMS / 1000.0, 0.001)
            sweep.timingFunction = CAMediaTimingFunction(name: .linear)
            sweep.fillMode = .both
            sweep.isRemovedOnCompletion = false
            mask.add(sweep, forKey: "wordSweep")

            wordOverlays.append(container)
        }
    }

    /// [word-sync] Freezes the word animations in place on pause and lets them carry on from
    /// there on resume. The overlays are only rebuilt after a seek: recreating them for an
    /// ordinary pause is visible as a flicker/jump.
    func syncWordPlayback(isPlaying: Bool, time: TimeInterval) {
        let playStateChanged = isPlaying != self.isPlaying
        self.isPlaying = isPlaying
        guard !wordOverlays.isEmpty else { return }

        // The song clock is re-read from the player around pause/resume, so small differences
        // are expected and aren't a seek.
        let seeked = frozenAtSongMS.map { abs($0 - time) > 500 } ?? false

        if !isPlaying {
            if playStateChanged {
                frozenAtSongMS = time
                for layer in wordOverlays.compactMap(\.layer) {
                    let pausedAt = layer.convertTime(CACurrentMediaTime(), from: nil)
                    layer.speed = 0
                    layer.timeOffset = pausedAt
                }
            } else if seeked {
                rebuildWordOverlays(nowSongMS: time)
            }
        } else if playStateChanged {
            if seeked {
                rebuildWordOverlays(nowSongMS: time)
            } else {
                for layer in wordOverlays.compactMap(\.layer) {
                    let pausedAt = layer.timeOffset
                    layer.speed = 1
                    layer.timeOffset = 0
                    layer.beginTime = 0
                    layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
                }
                frozenAtSongMS = nil
            }
        }
    }

    private func rebuildWordOverlays(nowSongMS: TimeInterval, fadeIn: Bool = false) {
        let texts = wordOverlaysBuiltForText
        clearWordOverlays()
        wordOverlaysBuiltForText = texts
        if let wordHighlight {
            setupWordOverlays(wordHighlight: wordHighlight, over: primaryLabel,
                              font: primaryFont, nowSongMS: nowSongMS, fadeIn: fadeIn)
        }
        if let annotationHighlight {
            setupWordOverlays(wordHighlight: annotationHighlight, over: annotationLabel,
                              font: annotationFont, nowSongMS: nowSongMS, fadeIn: fadeIn)
        }
    }

    /// [word-sync] Per-letter emphasis for a held word. Returns false (building nothing) when the
    /// word's letters can't be located, so the caller falls back to the plain per-word overlay.
    ///
    /// Structure: `container` (the word) holds a grey host and a white host; the white host carries
    /// the word-level sweep mask, so the sweep stays linear across the whole word. Inside each host
    /// every letter has its own small view, centred on that letter, so its scale pivots on the letter;
    /// each letter view contains a full-word label with only that letter visible (the others are
    /// clear), which keeps the glyph exactly where the word label would draw it. The lift and swell
    /// are scheduled once per letter, on both the grey and the white copy.
    private func setupEmphasizedWord(span: LyricWordHighlight.WordSpan, container: NSView, wordRect rect: NSRect,
                                     displayedText: String, font: NSFont, textW: CGFloat,
                                     alignment: NSTextAlignment, wordBeginMediaTime: CFTimeInterval,
                                     fadeIn: Bool) -> Bool {
        let characters = Array(span.text)
        var letters: [(index: Int, rect: NSRect)] = []
        for (offset, character) in characters.enumerated() where !character.isWhitespace {
            let start = span.charRange.lowerBound + offset
            guard let charRect = wordRect(for: start..<(start + 1), in: displayedText, font: font,
                                          width: textW, alignment: alignment) else { continue }
            letters.append((offset, charRect))
        }
        guard !letters.isEmpty else { return false }

        let greyHost = FlippedView(frame: NSRect(origin: .zero, size: rect.size))
        greyHost.wantsLayer = true
        greyHost.alphaValue = LyricWordHighlight.unsungAlpha
        container.addSubview(greyHost)
        let whiteHost = FlippedView(frame: NSRect(origin: .zero, size: rect.size))
        whiteHost.wantsLayer = true
        container.addSubview(whiteHost)

        if fadeIn {
            let dim = CABasicAnimation(keyPath: "opacity")
            dim.fromValue = 1.0
            dim.toValue = LyricWordHighlight.unsungAlpha
            dim.duration = Self.focusFadeDuration
            dim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            greyHost.layer?.add(dim, forKey: "unsungDim")
        }

        // Same soft-edged sweep as a normal word, on the white host as a whole.
        let featherPoints: CGFloat = 10 * lyricScale
        let featherFrac = min(0.4, featherPoints / max(rect.width, 1))
        let mask = CAGradientLayer()
        mask.colors = [NSColor.white.cgColor, NSColor.clear.cgColor]
        mask.locations = [-featherFrac as NSNumber, 0 as NSNumber]
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.anchorPoint = .zero
        mask.bounds = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
        whiteHost.layer?.mask = mask
        let sweep = CABasicAnimation(keyPath: "locations")
        sweep.fromValue = [-featherFrac, 0] as [NSNumber]
        sweep.toValue = [1, 1 + featherFrac] as [NSNumber]
        sweep.beginTime = wordBeginMediaTime
        sweep.duration = max(span.durationMS / 1000.0, 0.001)
        sweep.timingFunction = CAMediaTimingFunction(name: .linear)
        sweep.fillMode = .both
        sweep.isRemovedOnCompletion = false
        mask.add(sweep, forKey: "wordSweep")

        let durationSeconds = span.durationMS / 1000.0
        let stagger = letters.count > 1
            ? min(Self.emphasisStaggerSpan, durationSeconds * Self.emphasisStaggerSpanMaxFraction) / Double(letters.count - 1)
            : 0

        for (order, letter) in letters.enumerated() {
            let relative = NSRect(x: letter.rect.minX - rect.minX, y: letter.rect.minY - rect.minY,
                                  width: letter.rect.width, height: letter.rect.height)
            let attributed = NSMutableAttributedString(string: span.text, attributes: [
                .font: font, .foregroundColor: NSColor.clear
            ])
            // Only this letter is visible. NSRange works in UTF-16, so convert from the Character offset.
            let utf16Start = String(characters[..<letter.index]).utf16.count
            let utf16Length = String(characters[letter.index]).utf16.count
            attributed.addAttribute(.foregroundColor, value: NSColor.white,
                                    range: NSRange(location: utf16Start, length: utf16Length))

            let begin = wordBeginMediaTime + Self.emphasisFirstLetterDelay + Double(order) * stagger
            for host in [greyHost, whiteHost] {
                let letterView = FlippedView(frame: relative)
                letterView.wantsLayer = true
                let label = NSTextField(labelWithString: span.text)
                configureWordLabel(label, font: font)
                label.attributedStringValue = attributed
                label.frame = NSRect(x: -relative.minX, y: -relative.minY, width: rect.width, height: rect.height)
                letterView.addSubview(label)
                host.addSubview(letterView)

                // Lift and swell are one spring on the whole transform, because a layer-backed
                // NSView's layer is anchored at its top-left corner, not its centre: a plain
                // scale would grow the letter down and to the right. The scale is made about the
                // letter's centre here instead, so it swells in place.
                var settled = CATransform3DIdentity
                settled.m11 = Self.emphasisScale
                settled.m22 = Self.emphasisScale
                settled.m41 = relative.width / 2 * (1 - Self.emphasisScale)
                settled.m42 = relative.height / 2 * (1 - Self.emphasisScale) - Self.emphasisLift
                let emphasis = CASpringAnimation(keyPath: "transform")
                emphasis.mass = 1
                emphasis.stiffness = Self.emphasisSpringStiffness
                emphasis.damping = Self.emphasisSpringDamping
                emphasis.initialVelocity = 0
                emphasis.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
                emphasis.toValue = NSValue(caTransform3D: settled)
                emphasis.beginTime = begin
                emphasis.duration = emphasis.settlingDuration
                emphasis.fillMode = .both
                emphasis.isRemovedOnCompletion = false
                letterView.layer?.add(emphasis, forKey: "letterEmphasis")
            }
        }
        return true
    }

    private func configureWordLabel(_ label: NSTextField, font: NSFont) {
        label.font = font
        label.isBezeled = false
        label.drawsBackground = false
        label.isEditable = false
        label.isSelectable = false
        label.lineBreakMode = .byClipping
        label.usesSingleLineMode = true
    }

    /// Drops the word overlays so the next `configure` builds them again from the new timings.
    func discardWordOverlays() {
        clearWordOverlays()
        wordHighlight = nil
        annotationHighlight = nil
        lastHighlightSignature = nil
    }

    private func clearWordOverlays() {
        for container in wordOverlays { container.removeFromSuperview() }
        wordOverlays = []
        wordOverlaysBuiltForText = nil
    }

    /// [word-sync] Sets each highlighted label's base string (every word's own range made transparent --
    /// see LyricWordHighlight.baseAttributedString) once. No-op unless this cell is the active
    /// line and has word timings; a no-op on repeat calls too, since the base string doesn't
    /// change as time passes -- everything time-dependent is handled by the per-word Core
    /// Animation animations scheduled in setupWordOverlays, not by polling here.
    func updateWordHighlight(time: TimeInterval) {
        guard hasWordHighlight, lastHighlightSignature == nil else { return }
        lastHighlightSignature = 0
        if let wordHighlight {
            primaryLabel.attributedStringValue = wordHighlight.baseAttributedString(font: primaryFont,
                                                                                    alignment: primaryLabel.alignment)
        }
        if let annotationHighlight {
            annotationLabel.attributedStringValue = annotationHighlight.baseAttributedString(font: annotationFont,
                                                                                             alignment: annotationLabel.alignment)
        }
    }

    // MARK: Translation tuck / untuck

    /// The translation as it was before a refresh, so it can be animated away if the refresh removes it.
    struct TranslationSnapshot {
        let text: String
        let frame: NSRect
        let alpha: CGFloat
    }

    func translationSnapshot() -> TranslationSnapshot? {
        guard !translationLabel.isHidden, !translationLabel.stringValue.isEmpty else { return nil }
        return TranslationSnapshot(text: translationLabel.stringValue, frame: translationLabel.frame,
                                   alpha: translationLabel.alphaValue)
    }

    /// How the lines move when a translation is shown or hidden. Measured off Apple Music, the
    /// lines leave at once and glide to a stop rather than starting from rest like a spring does:
    /// about 17% of the way after 25ms, 63% after 125ms, 90% after 260ms, settled by 0.5s. This
    /// cubic bezier over 0.6s fits those samples (and those of hiding) to within a few percent.
    static func tuckSpring(keyPath: String, from: CGFloat) -> CABasicAnimation {
        let anim = CABasicAnimation(keyPath: keyPath)
        anim.fromValue = from
        anim.toValue = 0.0
        anim.isAdditive = true
        anim.duration = 0.6
        anim.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 1.0, 0.5, 1.0)
        anim.fillMode = .backwards
        anim.isRemovedOnCompletion = true
        return anim
    }

    /// Animates this cell's translation appearing or disappearing, once the refresh has run.
    /// A translation coming in fades in over 0.2s while dropping into place from behind the
    /// lyric; one going away fades out in 0.08s while tucking up into it.
    func animateTranslationChange(from old: TranslationSnapshot?) {
        let nowShown = !translationLabel.isHidden && !translationLabel.stringValue.isEmpty
        switch (old != nil, nowShown) {
        case (false, true):
            translationLabel.wantsLayer = true
            guard let layer = translationLabel.layer else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.0
            fade.duration = 0.2
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .backwards
            layer.add(fade, forKey: "translationFade")
            layer.add(Self.tuckSpring(keyPath: "transform.translation.y", from: -18 * lyricScale),
                      forKey: "translationTuck")
        case (true, false):
            guard let old else { return }
            let ghost = NSTextField(labelWithString: old.text)
            ghost.font = translationFont
            ghost.textColor = translationLabel.textColor
            ghost.alphaValue = old.alpha
            ghost.maximumNumberOfLines = 0
            ghost.lineBreakMode = .byWordWrapping
            ghost.frame = old.frame
            ghost.wantsLayer = true
            // Behind the lyric, so it reads as tucking into it.
            addSubview(ghost, positioned: .below, relativeTo: primaryLabel)
            guard let layer = ghost.layer else { ghost.removeFromSuperview(); return }
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak ghost] in ghost?.removeFromSuperview() }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = Float(old.alpha)
            fade.toValue = 0.0
            fade.duration = 0.08
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "ghostFade")
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            rise.fromValue = 0.0
            rise.toValue = -8 * lyricScale
            rise.duration = 0.08
            rise.timingFunction = CAMediaTimingFunction(name: .easeIn)
            rise.fillMode = .forwards
            rise.isRemovedOnCompletion = false
            layer.add(rise, forKey: "ghostRise")
            CATransaction.commit()
            ghost.alphaValue = 0   // model value: stays invisible if the animation is ever dropped
        default:
            break
        }
    }

    /// Vertical centre of the lyric itself (any leading aside and the main text), without the
    /// translation or a trailing aside under it. The line is anchored by this, so showing or hiding
    /// a translation leaves the lyric where it is and only moves what is below it.
    var anchorMidY: CGFloat { (primaryLabel.frame.maxY + cellPad) / 2 }

    func configure(primaryText: String, translationText: String?,
                   isCurrentLine: Bool, isLastLine: Bool, isPastLine: Bool,
                   blurRadius: CGFloat, animationDelay: Double = 0,
                   skipAnimations: Bool = false,
                   wordTimings: [LyricWord]? = nil, currentTimeMS: TimeInterval = 0) {
        // A leading or trailing bracketed aside is split out into its own smaller line, with or
        // without a translation (the translation covers the main text only).
        if let extracted = extractBracketAnnotation(from: primaryText) {
            primaryLabel.stringValue = extracted.main
            annotationLabel.stringValue = extracted.annotation
            annotationLabel.isHidden = false
            annotationPosition = extracted.position
            // Trailing (after-line) asides read better hugging the end of the line below;
            // leading (before-line) ones stay left-aligned like the main lyric above them.
            annotationLabel.alignment = (extracted.position == .below) ? .right : .left
        } else {
            primaryLabel.stringValue = primaryText
            annotationLabel.isHidden = true
            annotationPosition = nil
        }
        if let t = translationText, !t.isEmpty {
            translationLabel.stringValue = t
            translationLabel.isHidden = false
        } else {
            translationLabel.isHidden = true
        }

        // [word-sync] The stringValue assignment above reset any highlighting; re-apply it right
        // away so there's no frame of fully-lit text before the next tick. The per-word overlay
        // creation is deferred until after layoutLabels() runs below (see the end of this
        // function) -- primaryLabel.frame isn't updated to this call's correct value until
        // then. Unsung words sit exactly where the plain text was and rise from there, so
        // building them as the line takes focus doesn't make it dip.
        wordHighlight = LyricWordHighlight(wordTimings: wordTimings, fullText: primaryText,
                                           displayedText: primaryLabel.stringValue,
                                           searchFromEnd: annotationPosition == .above)
        annotationHighlight = annotationPosition.flatMap { position in
            LyricWordHighlight(wordTimings: wordTimings, fullText: primaryText,
                               displayedText: annotationLabel.stringValue,
                               searchFromEnd: position == .below)
        }
        // Only lines being sung get per-word layers; a line that just finished keeps its own
        // while it fades out. Everything else is plain text, dimmed by the cell like any other
        // lyric -- unsung grey on top of that left upcoming lines nearly invisible, and layers
        // for many lines under blur are expensive to move.
        if !(isCurrentLine || (isPastLine && wordOverlaysBuiltForText != nil)) {
            wordHighlight = nil
            annotationHighlight = nil
        }
        primaryLabel.textColor = .white
        annotationLabel.textColor = .white
        if !hasWordHighlight {
            clearWordOverlays()
        }
        lastHighlightSignature = nil
        updateWordHighlight(time: currentTimeMS)

        let targetAlpha: CGFloat = (isLastLine || isPastLine) ? 0 : (isCurrentLine ? 1.0 : 0.35)
        let focusChanged = isCurrentLine != lastIsCurrentLine
        lastIsCurrentLine = isCurrentLine

        let fromRadius = lastBlurRadius
        lastBlurRadius = blurRadius

        // Snap instantly when the caller requests no animation (song change, first lyric, etc.).
        // Exception: the currently-focused cell always animates so the unblur transition
        // is visible even on the nil → non-nil index transition.
        if skipAnimations && !isCurrentLine {
            alphaValue = targetAlpha
            applyBlur(radius: blurRadius)
            layoutLabels()
            return
        }

        if focusChanged {
            let animDuration = Self.focusFadeDuration
            DispatchQueue.main.asyncAfter(deadline: .now() + animationDelay) { [weak self] in
                guard let self else { return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = animDuration
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    self.animator().alphaValue = targetAlpha
                }
                // Only animate blur if there's an actual blur change (respects blurFullscreen pref).
                if fromRadius != blurRadius {
                    self.animateBlur(from: fromRadius, to: blurRadius)
                } else {
                    self.applyBlur(radius: blurRadius)
                }
            }
        } else {
            alphaValue = targetAlpha
            if fromRadius != blurRadius {
                animateBlur(from: fromRadius, to: blurRadius)
            } else {
                applyBlur(radius: blurRadius)
            }
        }

        layoutLabels()

        // [word-sync] Only now, after layoutLabels() has given primaryLabel its correct frame
        // for this call's content, is it safe to position the per-word overlays off of it.
        // configure() runs on every refresh of this cell, for every line, not just once -- an
        // unrelated refresh (blur toggle, translation toggle, the multi-focus recheck, a
        // different line becoming current, etc.) firing while THIS line's overlays already
        // exist and are mid-animation (or already settled) must not rebuild them: that would
        // destroy every word's progress and restart them all from their low starting position.
        // Only rebuild when the displayed text itself is new (first time this line's overlays
        // are being built at all, or its text changed, e.g. a romanization toggle).
        if hasWordHighlight {
            let texts = [wordHighlight?.displayedText ?? "", annotationHighlight?.displayedText ?? ""]
            // Only once the cell has a width: with none, no overlays can be built, and marking
            // them built would stop a later refresh from trying again.
            if wordOverlaysBuiltForText != texts, bounds.width > 0 {
                wordOverlaysBuiltForText = texts
                rebuildWordOverlays(nowSongMS: currentTimeMS, fadeIn: focusChanged && isCurrentLine && isPlaying)
            }
        }
    }

    private func applyBlur(radius: CGFloat) {
        if radius > 0, let f = CIFilter(name: "CIGaussianBlur") {
            f.setValue(radius, forKey: kCIInputRadiusKey)
            layer?.filters = [f]
        } else {
            layer?.filters = []
        }
    }

    private func animateBlur(from fromRadius: CGFloat, to toRadius: CGFloat) {
        guard let layer = layer else {
            applyBlur(radius: toRadius)
            return
        }
        // Install the destination (or a zero-radius placeholder) so CA has a filter to animate.
        let f = CIFilter(name: "CIGaussianBlur")!
        f.setValue(max(toRadius, 0.0), forKey: kCIInputRadiusKey)
        layer.filters = [f]

        // Timing measured from Apple Music's own fullscreen lyrics (traced live via lldb): each
        // per-line blur-radius step uses a fast 0.12s transition on a custom cubic-bezier.
        // But that was only ever observed for SMALL steps (radius moving by ~1 at a time,
        // never past 4) -- our radii are scaled 1.5x from that, so the threshold below is too.
        // The "no active line yet" placeholder (9.0) is a much bigger jump that Apple's
        // own curve was never measured against; forcing it through the same fast timing
        // left that first reveal visibly still-blurred partway through, reading as dimmer
        // than every subsequent (small-delta) line change. Fall back to the slower,
        // gentler easing for jumps outside the range we actually measured.
        let delta = abs(toRadius - fromRadius)
        let isSmallStep = delta <= 3.0
        let duration: CFTimeInterval = isSmallStep ? 0.12 : 0.4
        let anim = CABasicAnimation(keyPath: "filters.CIGaussianBlur.inputRadius")
        anim.fromValue = fromRadius
        anim.toValue   = toRadius
        anim.duration  = duration
        anim.timingFunction = isSmallStep
            ? CAMediaTimingFunction(controlPoints: 0.33, 0, 0.2, 0.1)
            : CAMediaTimingFunction(name: .easeInEaseOut)
        anim.fillMode  = .forwards
        anim.isRemovedOnCompletion = false
        layer.add(anim, forKey: "blurAnim")

        // Once animation completes, clean up and apply final state.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            self?.layer?.removeAnimation(forKey: "blurAnim")
            self?.applyBlur(radius: toRadius)
        }
    }
}

// MARK: - Document view (positions cells manually, no Auto Layout)

class LyricsDocumentView: NSView {
    override var isFlipped: Bool { true }

    var lyricViews:   [LyricCellView] = []
    var topPadding:    CGFloat = 0
    var bottomPadding: CGFloat = 0

    /// Position every cell vertically within the current bounds width.
    override func layout() {
        super.layout()
        let w = bounds.width     // already accounts for the trailing inset set on frame
        guard w > 0 else { return }
        var y = topPadding
        for cell in lyricViews {
            let h = rowHeight(
                primary:     cell.primaryLabel.stringValue,
                translation: cell.translationLabel.isHidden ? nil : cell.translationLabel.stringValue,
                annotation:  cell.annotationLabel.isHidden ? nil : cell.annotationLabel.stringValue,
                cellWidth:   w)
            cell.frame = NSRect(x: 0, y: y, width: w, height: h)
            y += h
        }
    }

    /// Total document height for the given clip-view width.
    func computeTotalHeight(clipWidth: CGFloat) -> CGFloat {
        let w = max(0, clipWidth - trailInset)
        var h = topPadding + bottomPadding
        for cell in lyricViews {
            h += rowHeight(
                primary:     cell.primaryLabel.stringValue,
                translation: cell.translationLabel.isHidden ? nil : cell.translationLabel.stringValue,
                annotation:  cell.annotationLabel.isHidden ? nil : cell.annotationLabel.stringValue,
                cellWidth:   w)
        }
        return h
    }
}

// MARK: - Non-scrollable scroll view

/// The view only ever scrolls programmatically (to centre the active line). Every route a
/// person could scroll it by is swallowed here: trackpad / Magic Mouse / touch-screen
/// scrolling and momentum (all delivered as scroll-wheel events), swipe and pinch gestures,
/// and the keyboard scroll commands (arrows, space, page up/down, home/end).
class NonScrollableScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { false }
    override func scrollWheel(with event: NSEvent) { /* user scrolling disabled */ }
    override func swipe(with event: NSEvent) {}
    override func magnify(with event: NSEvent) {}
    override func smartMagnify(with event: NSEvent) {}
    override func keyDown(with event: NSEvent) {}
    override func pageUp(_ sender: Any?) {}
    override func pageDown(_ sender: Any?) {}
    override func scrollPageUp(_ sender: Any?) {}
    override func scrollPageDown(_ sender: Any?) {}
    override func scrollLineUp(_ sender: Any?) {}
    override func scrollLineDown(_ sender: Any?) {}
    override func scrollToBeginningOfDocument(_ sender: Any?) {}
    override func scrollToEndOfDocument(_ sender: Any?) {}
    override func moveUp(_ sender: Any?) {}
    override func moveDown(_ sender: Any?) {}
}

// MARK: - NSViewRepresentable

struct LyricsNSScrollView: NSViewRepresentable {

    let lyrics:                  [LyricLine]
    let currentIndex:            Int?
    let romanizedLyrics:         [String]
    let chineseConversionLyrics: [String]
    let translatedLyric:         [String]
    let blurFullscreen:          Bool
    let padding:                 CGFloat
    /// [word-sync] Whether playback is running (pauses the word-highlight display link when not).
    let isPlaying:               Bool
    /// [word-sync] Live song position in ms, read once per display frame to drive word highlighting.
    let currentTimeMS:           @MainActor () -> TimeInterval

    /// [word-sync] Apple Music moves to the next line about 1s before its first word (measured: the
    /// scroll starts ~1.0s ahead and has mostly settled ~0.45s before the word), once the line
    /// before it has been sung. The player's own index only advances 400ms ahead.
    private static let nextLineLeadMS: TimeInterval = 1000
    /// Size of the lyrics relative to the size they were designed at (1 = 51pt lines).
    var scale:                   CGFloat = 1

    // MARK: Coordinator

    class Coordinator: NSObject {
        var scrollView:   NonScrollableScrollView!
        var documentView: LyricsDocumentView!

        // Shadow copies for change detection
        var prevLyrics:            [LyricLine] = []
        var prevIndex:             Int?         = nil
        var prevIndexWasNil:       Bool         = true
        var prevRomanized:         [String]     = []
        var prevChinese:           [String]     = []
        var prevTranslated:        [String]     = []
        var prevBlur:              Bool         = false
        var prevPadding:           CGFloat      = 0
        var prevScale:             CGFloat      = 1
        /// Set when lyrics change so only the first async fires the pre-position logic.
        var pendingPrePosition:    Bool         = false

        // [word-sync] Display-link driver that re-renders the focused lines' word highlighting.
        @MainActor var wordDriver:    LyricWordHighlightDriver?
        /// The primary line plus any earlier ones still finishing their own words (see
        /// LyricsNSScrollView.focusedIndices) -- all ticked, not just the single primary cell.
        @MainActor var activeCells:   [LyricCellView] = []
        @MainActor var timeProvider:  (@MainActor () -> TimeInterval)?
        /// Re-evaluates focusedIndices fresh each tick, using the state as of the most recent
        /// updateNSView call (lyrics/currentIndex don't go stale between calls; only `time` does,
        /// and that's read separately every tick via timeProvider).
        @MainActor var focusedIndicesProvider: (() -> Set<Int>)?
        /// The line the view is treating as current right now (see `effectiveIndex`), re-read every
        /// tick: it can move ahead of the player's index purely from time passing.
        @MainActor var primaryIndexProvider: (() -> Int?)?
        @MainActor var lastFocusedIndices: Set<Int> = []
        /// Re-runs the full cell refresh -- used when focusedIndices changes purely from time
        /// passing (an extra focused line's own words finishing) with no other state change to
        /// otherwise trigger updateNSView's normal refresh path.
        @MainActor var refreshTick: (() -> Void)?

        /// [word-sync] Runs the driver only while playing a focused line that actually has word
        /// timings, and renders one frame on a pause/seek so the frozen state is current.
        @MainActor func syncWordDriver(isPlaying: Bool) {
            let shouldRun = isPlaying && activeCells.contains { $0.hasWordHighlight }
            wordDriver?.isPaused = !shouldRun
            if !shouldRun, let time = timeProvider?() {
                for cell in activeCells { cell.updateWordHighlight(time: time) }
            }
        }

        /// Sync the document view's frame to match the clip view's current width
        /// and the computed content height.  Call this any time lyrics or clip
        /// width may have changed.
        func syncDocumentFrame() {
            guard let sv = scrollView, let dv = documentView else { return }
            let clipW = sv.contentView.bounds.width
            guard clipW > 0 else { return }
            let h = dv.computeTotalHeight(clipWidth: clipW)
            let newFrame = NSRect(x: 0, y: 0, width: clipW - trailInset, height: h)
            if dv.frame != newFrame {
                dv.frame = newFrame
                dv.needsLayout = true
                sv.reflectScrolledClipView(sv.contentView)
            }
        }

        @objc func clipViewResized(_ note: Notification) {
            syncDocumentFrame()
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // [word-sync] CADisplayLink retains its target, so it has to be stopped explicitly.
    static func dismantleNSView(_ nsView: NonScrollableScrollView, coordinator: Coordinator) {
        coordinator.wordDriver?.stop()
        coordinator.wordDriver = nil
    }

    // MARK: makeNSView

    func makeNSView(context: Context) -> NonScrollableScrollView {
        let scrollView = NonScrollableScrollView()
        scrollView.hasVerticalScroller   = false
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground       = false
        scrollView.verticalScrollElasticity   = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.allowsMagnification = false
        scrollView.usesPredominantAxisScrolling = true

        let documentView = LyricsDocumentView()
        documentView.topPadding    = padding
        documentView.bottomPadding = padding
        // translatesAutoresizingMaskIntoConstraints = true (default) — fully frame-based,
        // no constraints that could propagate to SwiftUI's hosting view.
        scrollView.documentView = documentView

        let c = context.coordinator
        c.scrollView   = scrollView
        c.documentView = documentView

        // [word-sync]
        c.wordDriver = LyricWordHighlightDriver(view: scrollView) { [weak c] in
            guard let c, let time = c.timeProvider?() else { return }
            // A multi-line-focused line drops out of focus exactly when ITS OWN words finish --
            // purely from time passing, with no other state change to otherwise trigger a
            // normal refresh. Re-check every tick so that still happens promptly.
            let freshPrimary = c.primaryIndexProvider?()
            if let fresh = c.focusedIndicesProvider?(),
               fresh != c.lastFocusedIndices || freshPrimary != c.prevIndex {
                c.lastFocusedIndices = fresh
                c.refreshTick?()
            }
            for cell in c.activeCells { cell.updateWordHighlight(time: time) }
        }

        // Watch clip-view frame changes (window resize) to keep document width in sync.
        scrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            c, selector: #selector(Coordinator.clipViewResized(_:)),
            name: NSView.frameDidChangeNotification,
            object: scrollView.contentView)

        return scrollView
    }

    // MARK: updateNSView

    func updateNSView(_ nsView: NonScrollableScrollView, context: Context) {
        let c = context.coordinator
        c.timeProvider = currentTimeMS   // [word-sync]
        // [word-sync] Reassigned every call so these close over the current `self` (lyrics/
        // currentIndex as of the last update, which is all they need -- only `time` has to be
        // read fresh every tick, and that already goes through timeProvider above).
        c.focusedIndicesProvider = { [self] in
            focusedIndices(primary: effectiveIndex(time: currentTimeMS()), time: currentTimeMS())
        }
        c.primaryIndexProvider = { [self] in effectiveIndex(time: currentTimeMS()) }
        c.refreshTick = { [self] in
            let primary = effectiveIndex(time: currentTimeMS())
            c.prevIndex = primary
            c.prevIndexWasNil = primary == nil
            refreshCells(coordinator: c, focusIndex: primary, animated: true)
            // The line being held on screen may have just finished, or the next one is due: move on.
            c.syncDocumentFrame()
            if let idx = scrollIndex(primary: primary, focused: c.lastFocusedIndices) {
                scrollToCenter(coordinator: c, index: idx, animated: true)
            }
        }
        let primary = effectiveIndex(time: currentTimeMS())

        if padding != c.prevPadding {
            c.prevPadding = padding
            c.documentView.topPadding    = padding
            c.documentView.bottomPadding = padding
        }

        // The window was resized: re-measure everything at the new size before the checks below.
        let scaleChanged = abs(scale - c.prevScale) > 0.0001
        if scaleChanged {
            c.prevScale = scale
            setLyricScale(scale)
            for v in c.documentView.lyricViews { v.applyScale() }
            // Give every cell its new width and height now, so what is configured below
            // (word overlays in particular) is positioned against the final layout.
            c.syncDocumentFrame()
            c.documentView.needsLayout = true
            c.documentView.layoutSubtreeIfNeeded()
        }

        let lyricsChanged      = lyrics != c.prevLyrics
        let indexBecameValid   = c.prevIndexWasNil && primary != nil
        let suppressAnimations = lyricsChanged || indexBecameValid

        // Lyrics replaced while others were showing (a search result swapped in for the current
        // song): keep the cells and the scroll position so the swap isn't visible. A song change
        // clears the lyrics first, so it still gets a fresh set of cells.
        let hotSwap = lyricsChanged && !c.prevLyrics.isEmpty && !lyrics.isEmpty
        if lyricsChanged {
            c.prevLyrics = lyrics
            c.pendingPrePosition = true    // arm the one-shot pre-position
            rebuildCells(coordinator: c, reusingCells: hotSwap)   // always instant inside rebuildCells
        }

        let needsRefresh = lyricsChanged
            || primary              != c.prevIndex
            || romanizedLyrics      != c.prevRomanized
            || chineseConversionLyrics != c.prevChinese
            || translatedLyric      != c.prevTranslated
            || blurFullscreen       != c.prevBlur
            || scaleChanged
        
        // Capture before prevIndex is updated so we know if the index itself moved.
        let indexJustChanged = primary != c.prevIndex && primary != nil

        // Showing or hiding the translations (nothing else changing): remember where every line is
        // and what its translation looked like, to animate from once they have been laid out again.
        let translationToggled = !lyricsChanged && !scaleChanged && !indexBecameValid
            && primary != nil && primary == c.prevIndex
            && translatedLyric.isEmpty != c.prevTranslated.isEmpty
        var tuckBefore: (originY: CGFloat, tops: [CGFloat], snapshots: [LyricCellView.TranslationSnapshot?])?
        if translationToggled {
            c.documentView.layoutSubtreeIfNeeded()
            let cells = c.documentView.lyricViews
            tuckBefore = (c.scrollView.contentView.bounds.origin.y, cells.map { $0.frame.minY },
                          cells.map { $0.translationSnapshot() })
        }

        if needsRefresh {
            c.prevIndex             = primary
            c.prevIndexWasNil       = primary == nil
            c.prevRomanized         = romanizedLyrics
            c.prevChinese           = chineseConversionLyrics
            c.prevTranslated        = translatedLyric
            c.prevBlur              = blurFullscreen
            refreshCells(coordinator: c, focusIndex: primary, animated: !suppressAnimations && !scaleChanged)
        }

        // [word-sync] Every line has its own scheduled animations, not just the focused ones.
        let songTime = currentTimeMS()
        for cell in c.documentView.lyricViews { cell.syncWordPlayback(isPlaying: isPlaying, time: songTime) }
        c.syncWordDriver(isPlaying: isPlaying)   // [word-sync]

        // Sync document frame (content height may have changed).
        c.syncDocumentFrame()
        
        // For layout-only changes (romanization / translation toggle) correct the scroll
        // position synchronously — before AppKit renders — so the user never sees a jump.
        let layoutOnlyChange = needsRefresh && !indexJustChanged && !lyricsChanged
        if layoutOnlyChange, let idx = scrollIndex(primary: primary, focused: c.lastFocusedIndices) {
            c.documentView.layoutSubtreeIfNeeded()
            scrollToCenter(coordinator: c, index: idx, animated: false)

            if let before = tuckBefore, before.tops.count == c.documentView.lyricViews.count {
                // The lyric stays put; every line below glides from where it was to where it is
                // now (and every translation fades in or tucks away), instead of snapping.
                let newOrigin = c.scrollView.contentView.bounds.origin.y
                let cells = c.documentView.lyricViews
                for (i, cell) in cells.enumerated() {
                    cell.animateTranslationChange(from: before.snapshots[i])
                    guard abs(i - idx) <= 20, let layer = cell.layer else { continue }
                    let delta = (before.tops[i] - before.originY) - (cell.frame.minY - newOrigin)
                    guard abs(delta) > 0.5 else { continue }
                    layer.add(LyricCellView.tuckSpring(keyPath: "transform.translation.y", from: delta),
                              forKey: "tuckTranslation")
                }
            }
        }

        // A hot swap with the same current line: lay the new lines out and put the scroll back where
        // it was before anything is drawn, so nothing is seen to move.
        if hotSwap, !indexJustChanged, let idx = scrollIndex(primary: primary, focused: c.lastFocusedIndices) {
            c.documentView.layoutSubtreeIfNeeded()
            scrollToCenter(coordinator: c, index: idx, animated: false)
        }

        // Scroll after layout has settled.
        let targetIndex = scrollIndex(primary: primary, focused: c.lastFocusedIndices)
        DispatchQueue.main.async { [c] in
            c.syncDocumentFrame()   // re-check now that real dimensions are known
            if let idx = targetIndex {
                // A lyric is active — clear any pending pre-position and scroll to it.
                c.pendingPrePosition = false
                // Lyrics that just arrived, or an index that just became valid far down the song
                // (LyricFever was opened mid-song), jump straight to the line: animating from the
                // top would cascade every line up the screen.
                let jumpsFar = lyricsChanged || (indexBecameValid && idx > 1)
                self.scrollToCenter(coordinator: c, index: idx, animated: !jumpsFar)
            } else if c.pendingPrePosition, !self.lyrics.isEmpty {
                // New song loaded, no lyric active yet.
                // Consume the flag immediately so only THIS async fires the pre-position.
                c.pendingPrePosition = false

                // Compute first cell's midY directly from topPadding + rowHeight so we
                // don't depend on cell.frame being laid out yet.
                let sv  = c.scrollView!
                let dv  = c.documentView!
                sv.layoutSubtreeIfNeeded()
                c.syncDocumentFrame()
                let clipW = sv.contentView.bounds.width
                let docW  = max(0, clipW - trailInset)
                guard docW > 0 else { return }

                let first = self.lyrics[0]
                let primaryText: String
                if !self.romanizedLyrics.isEmpty              { primaryText = self.romanizedLyrics[0] }
                else if !self.chineseConversionLyrics.isEmpty { primaryText = self.chineseConversionLyrics[0] }
                else                                          { primaryText = first.words }
                var firstMain = primaryText
                var firstAnnotation: String? = nil
                var firstAnnotationAbove = false
                if let extracted = extractBracketAnnotation(from: primaryText) {
                    firstMain = extracted.main
                    firstAnnotation = extracted.annotation
                    firstAnnotationAbove = extracted.position == .above
                }

                // Anchored by the lyric itself, so the translation under it doesn't count.
                let firstH   = rowHeight(primary: firstMain, translation: nil,
                                         annotation: firstAnnotationAbove ? firstAnnotation : nil, cellWidth: docW)
                let cellMidY = dv.topPadding + firstH / 2
                let visH     = sv.contentView.bounds.height
                let anchor   = (visH - 150) / 2
                let targetY  = max(0, cellMidY - anchor)
                sv.contentView.scroll(to: NSPoint(x: 0, y: targetY))
                sv.reflectScrolledClipView(sv.contentView)
            }
            // No current line but no pending pre-position → keep current scroll position.
        }
    }

    // MARK: Cell management

    private func rebuildCells(coordinator: Coordinator, reusingCells: Bool = false) {
        let dv = coordinator.documentView!
        if reusingCells {
            // Keep the cells that are already laid out, with their alpha, blur and size, and only
            // add or drop the ones at the end. A brand-new cell has no width until the document view
            // lays it out, and a word-synced line configured at zero width gets no word overlays.
            var views = dv.lyricViews
            while views.count > lyrics.count { views.removeLast().removeFromSuperview() }
            while views.count < lyrics.count {
                let view = LyricCellView(frame: NSRect(x: 0, y: 0, width: dv.bounds.width, height: 1))
                dv.addSubview(view)
                views.append(view)
            }
            dv.lyricViews = views
            // The old lines' word overlays carry the old timings; each is rebuilt for the new ones.
            for v in views { v.discardWordOverlays() }
        } else {
            for v in dv.lyricViews { v.removeFromSuperview() }
            dv.lyricViews = lyrics.map { _ in LyricCellView() }
            for v in dv.lyricViews { dv.addSubview(v) }
        }
        // The new cells have no frames yet; make sure a scroll computed before the next display
        // pass sees them laid out, instead of reading every cell at y = 0.
        dv.needsLayout = true
        refreshCells(coordinator: coordinator, focusIndex: effectiveIndex(time: currentTimeMS()), animated: false)
    }

    /// [word-sync] The line the view treats as current. Normally the player's index, but a
    /// word-synced line that has been fully sung hands focus to the next line early, ~1s before
    /// its first word (see `nextLineLeadMS`) -- never before the line has finished, so it is
    /// never cut off, and never for line-synced lyrics, whose lines have no end time to wait for.
    /// A pure function of the time, so a seek or a pause can't leave it stale.
    private func effectiveIndex(time: TimeInterval) -> Int? {
        guard let currentIndex else { return nil }
        let next = currentIndex + 1
        guard currentIndex < lyrics.count, next < lyrics.count,
              let lastWord = lyrics[currentIndex].wordTimings?.last else { return currentIndex }
        let lineEnd = lastWord.startTimeMS + lastWord.durationMS
        let nextStart = lyrics[next].wordTimings?.first?.startTimeMS ?? lyrics[next].startTimeMS
        return time >= max(lineEnd, nextStart - Self.nextLineLeadMS) ? next : currentIndex
    }

    /// [word-sync] The primary active line, plus any earlier lines whose own last word hasn't
    /// finished yet -- so a line being sung across into the next one's start doesn't drop out
    /// of focus just because playback nominally moved on. Looks backward only: a line is kept
    /// exactly as long as its own words are still ongoing, never forced to stay past that, and
    /// only for lines that actually have word timings to overlap with in the first place.
    private func focusedIndices(primary: Int?, time: TimeInterval) -> Set<Int> {
        guard let primary else { return [] }
        var result: Set<Int> = [primary]
        var i = primary - 1
        while i >= 0 {
            guard let wordTimings = lyrics[i].wordTimings, let lastWord = wordTimings.last else { break }
            guard time < lastWord.startTimeMS + lastWord.durationMS else { break }
            result.insert(i)
            i -= 1
        }
        return result
    }

    /// [word-sync] The line to scroll to: normally the primary one, but while an earlier line is
    /// still being sung over it, stay on that earlier line so it isn't pushed off screen yet.
    /// Only a real overlap counts (it ends after the primary line starts) -- the primary index
    /// advances slightly early, which alone shouldn't delay the scroll.
    private func scrollIndex(primary: Int?, focused: Set<Int>) -> Int? {
        guard let primary, primary < lyrics.count else { return primary }
        let primaryStart = lyrics[primary].startTimeMS
        let overlapping = focused.filter { i in
            guard i < primary, let lastWord = lyrics[i].wordTimings?.last else { return false }
            return lastWord.startTimeMS + lastWord.durationMS > primaryStart
        }
        return overlapping.min() ?? primary
    }

    private func refreshCells(coordinator: Coordinator, focusIndex: Int?, animated: Bool = true) {
        let count = lyrics.count
        let focused = focusedIndices(primary: focusIndex, time: currentTimeMS())
        for (i, view) in coordinator.documentView.lyricViews.enumerated() {
            guard i < count else { break }
            let element = lyrics[i]

            let primary: String
            if !romanizedLyrics.isEmpty, i < romanizedLyrics.count {
                primary = romanizedLyrics[i]
            } else if !chineseConversionLyrics.isEmpty, i < chineseConversionLyrics.count {
                primary = chineseConversionLyrics[i]
            } else {
                primary = element.words
            }

            let translation: String?
            if !translatedLyric.isEmpty, i < translatedLyric.count,
               translationSourceText(for: element.words) != translatedLyric[i] {
                translation = translatedLyric[i]
            } else {
                translation = nil
            }

            let isCurrentLine = focused.contains(i)
            let isPastLine = (focusIndex.map { i < $0 } ?? false) && !isCurrentLine
            // An extra focused (still-finishing) line reads as fully in-focus like the primary
            // one -- zero distance, same as the primary gets -- not partway dimmed/blurred.
            let distance   = isCurrentLine ? 0 : (focusIndex.map { abs(i - $0) } ?? 0)
            // Before the first line (the song has only just started) the blur ramp starts from just
            // above line 0, as if a line before it were current, so line 0 is one step away. That
            // way nothing jumps when line 0 becomes current.
            let blurDistance = isCurrentLine ? 0 : abs(i - (focusIndex ?? -1))
            let animDelay  = isPastLine ? 0 : min(Double(distance) * 0.05, 0.3)

            view.configure(
                primaryText:     primary,
                translationText: translation,
                isCurrentLine:   isCurrentLine,
                isLastLine:      (i == count - 1),
                isPastLine:      isPastLine,
                blurRadius:      !blurFullscreen ? 0.0
                                 : min(CGFloat(blurDistance) * 2.25, 9.0) * scale,
                animationDelay:  animDelay,
                skipAnimations:  !animated,
                wordTimings:     element.wordTimings,                  // [word-sync]
                currentTimeMS:   currentTimeMS())                      // [word-sync]
        }
        // [word-sync]
        let views = coordinator.documentView.lyricViews
        coordinator.activeCells = focused.sorted().compactMap { $0 < views.count ? views[$0] : nil }
        coordinator.lastFocusedIndices = focused
    }

    // MARK: Scrolling

    private func scrollToCenter(coordinator: Coordinator, index: Int, animated: Bool) {
        let dv = coordinator.documentView!
        let sv = coordinator.scrollView!
        guard index < dv.lyricViews.count else { return }

        dv.layoutSubtreeIfNeeded()

        let cell  = dv.lyricViews[index]
        let cellY = cell.frame.minY + cell.anchorMidY   // document-view coordinates (flipped, top-down)
        let visH  = sv.contentView.bounds.height
        let docH  = dv.frame.height

        // Anchor the focused lyric at the vertical centre of the album art on the left panel.
        // Left panel layout (FullscreenView): Spacer / albumArt(550pt) / spacing(8) /
        //   titleGroup(35pt) / spacing(8) / buttons(25pt) / spacing(8) / tooltip(20pt) / Spacer
        // belowAlbumArt = 8+35+8+25+8+20 = 104 pt
        // albumArtCentreY = (screenH − 654) / 2 + 275 = (screenH − 104) / 2
        // Since the lyrics scroll view now fills the full panel, visH ≈ screenH, so:
        // Apple Music fullscreen keeps the active line ~38% down from the top of the pane (measured).
        let anchor = visH * 0.38

        let rawY  = cellY - anchor
        let targetY = max(0, min(rawY, max(0, docH - visH)))
        let target = NSPoint(x: 0, y: targetY)

        if animated {
            let scrollDelta = targetY - sv.contentView.bounds.origin.y

            // Snap the scroll view instantly to its final position.
            sv.contentView.scroll(to: target)
            sv.reflectScrolledClipView(sv.contentView)

            // Only stagger if there's meaningful movement, and not for a jump of more than a screen
            // (scrubbing, skipping far, opening mid-song): the lines would fly across the pane.
            guard abs(scrollDelta) > 1, abs(scrollDelta) <= visH else { return }

            let staggerDelay = 0.04                    // measured ~0.04s per line, lines below start later

            // Animate only cells near the visible area (index ± 20).
            let lo = max(0, index - 20)
            let hi = min(dv.lyricViews.count - 1, index + 20)
            for i in lo...hi {
                let cellView = dv.lyricViews[i]
                guard let layer = cellView.layer else { continue }

                // Cancel any in-flight stagger, but remember where the cell currently *appears*
                // so a new line change retargets smoothly instead of snapping back to the start.
                let residual = (layer.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat) ?? 0
                layer.removeAnimation(forKey: "staggerTranslation")


                // Stagger outward from the *outgoing* lyric, not the incoming one.
                // When scrolling down, Lyric 1 (index-1) should lead so it visually
                // departs first; Lyric 2 (new current) follows.  Using the new current
                // as the epicenter caused Lyric 2 to fire first and appear to "push"
                // Lyric 1 upward.
                let epicenter = scrollDelta > 0 ? max(lo, index - 1) : min(hi, index + 1)
                // Apple Music cascade: the outgoing line and everything on the leading side move first,
                // lines further in the direction of travel start progressively later.
                let trailing = scrollDelta > 0 ? (i - epicenter) : (epicenter - i)
                let delay = min(Double(max(0, trailing)) * staggerDelay, 0.3)
                // Model is already at identity (final state).
                layer.transform = CATransform3DIdentity

                // Animate from old visual position (offset by scrollDelta) to identity, using
                // the real spring constants measured off Apple Music's own fullscreen lyrics
                // (traced live via lldb against -[CALayer addAnimation:forKey:]):
                // mass 1, stiffness 100, damping 18 -- dampingRatio 0.9, settles in ~0.89s.
                let anim = CASpringAnimation(keyPath: "transform.translation.y")
                anim.mass = 1
                anim.stiffness = 100
                anim.damping = 18
                anim.initialVelocity = 0
                anim.fromValue = scrollDelta + residual   // where the cell appeared to be before the snap
                anim.toValue   = 0.0
                anim.beginTime = CACurrentMediaTime() + delay
                anim.duration  = anim.settlingDuration
                anim.fillMode  = .backwards    // show fromValue before beginTime
                anim.isRemovedOnCompletion = true
                layer.add(anim, forKey: "staggerTranslation")
            }
        } else {
            sv.contentView.scroll(to: target)
            sv.reflectScrolledClipView(sv.contentView)
        }
    }

    private func scrollToTop(coordinator: Coordinator, animated: Bool) {
        let sv = coordinator.scrollView!
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                sv.contentView.animator().setBoundsOrigin(.zero)
            }
            sv.reflectScrolledClipView(sv.contentView)
        } else {
            sv.contentView.scroll(to: .zero)
            sv.reflectScrolledClipView(sv.contentView)
        }
    }
}
#endif
