//
//  LyricWordHighlight.swift
//  Lyric Fever
//
//  Word-by-word ("karaoke wipe") highlighting for the fullscreen lyrics' active line, for
//  providers that supply per-word timings (QQMusic, Kugou, LRCLIB — see LyricLine.wordTimings).
//
//  Modeled directly off Apple Music's own fullscreen lyrics, traced live via lldb against
//  -[CALayer addAnimation:forKey:]: each word gets its own layer that (a) reveals its text
//  left-to-right via a growing mask (bounds.size/position.x, linear easing, duration = that
//  word's real sung duration -- a literal sweep through the glyph shapes, not a color/alpha
//  fade) and (b) lifts into place once via a soft spring (mass 1, stiffness 14, damping 7)
//  when it starts being sung.
//
//  Held words (see WordSpan.isHeld) get Apple Music's per-letter emphasis on top: each letter
//  springs up and swells slightly on its own delay, a wave that runs ahead of the sweep (see
//  setupEmphasizedWord in LyricsNSScrollView.swift; values measured off a screen recording).
//
//  Every word in the line gets this treatment from the moment the line becomes current, not
//  just the one word currently sweeping: the not-yet-sung ones sit grey, already at the lift's
//  starting (slightly lower) position, so there's nothing to pop into existence when a word
//  actually starts -- it's already there, and just continues the same motion it was always
//  going to make.
//
//  Everything specific to this feature lives here, so the hooks in LyricsNSScrollView.swift and
//  FullscreenView.swift are just a few lines each (tagged "[word-sync]").
//

#if os(macOS)
import AppKit

/// One word's placement in time.
struct LyricWordHighlight {
    /// How dim not-yet-sung text is, relative to fully sung (1.0).
    /// Measured off Apple Music's active line: unsung text sits at ~0.75-0.8 of fully sung.
    static let unsungAlpha: CGFloat = 0.78

    /// A word counts as held, and gets the per-letter emphasis, when it is sung for at least this
    /// long (ms). Apple Music emphasised a word swept over ~0.9s and left one swept over ~0.8s alone.
    static let heldMinDurationMS: TimeInterval = 800
    /// A word of Chinese, Japanese or Korean characters also has to be slow per character, since a
    /// word of several characters sung at an even pace is just a normal word. Apple Music left
    /// a four-syllable word sung at ~0.2s a syllable alone and emphasised a three-syllable one
    /// sung at ~0.3s a syllable.
    static let heldMinPerCharacterMS: TimeInterval = 300

    struct WordSpan {
        let text: String
        /// Character-offset range into `displayedText`.
        let charRange: Range<Int>
        let startTimeMS: TimeInterval
        let durationMS: TimeInterval

        /// Whether this word is held long enough for the per-letter emphasis.
        var isHeld: Bool {
            let characters = text.filter { !$0.isWhitespace }
            guard !characters.isEmpty, durationMS >= LyricWordHighlight.heldMinDurationMS else { return false }
            guard characters.unicodeScalars.contains(where: Self.isCJK) else { return true }
            return durationMS / Double(characters.count) >= LyricWordHighlight.heldMinPerCharacterMS
        }

        private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 0x1100...0x11FF, 0x3040...0x30FF, 0x3130...0x318F, 0x3400...0x4DBF,
                 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF:
                return true
            default:
                return false
            }
        }
    }

    let displayedText: String
    let wordSpans: [WordSpan]

    /// Returns nil when there's nothing to highlight word-by-word: the line has no word timings,
    /// or `fullText` isn't the original text and can't be lined up with it (e.g. romanized).
    ///
    /// `displayedText` is what the label actually shows: either all of `fullText`, or one piece
    /// of it (the main lyric or the bracketed aside split out of it). `searchFromEnd` says which
    /// occurrence the piece is when the same words appear twice, e.g. "(stay) stay".
    init?(wordTimings: [LyricWord]?, fullText: String, displayedText: String, searchFromEnd: Bool = false) {
        guard let wordTimings, !wordTimings.isEmpty, !displayedText.isEmpty,
              let pieceRange = fullText.range(of: displayedText, options: searchFromEnd ? .backwards : [])
        else { return nil }

        var spans: [WordSpan] = []
        var joined = ""
        for word in wordTimings {
            guard !word.text.isEmpty else { continue }
            let range = joined.count..<(joined.count + word.text.count)
            spans.append(WordSpan(text: word.text, charRange: range,
                                   startTimeMS: word.startTimeMS, durationMS: word.durationMS))
            joined += word.text
        }
        guard !spans.isEmpty else { return nil }

        let fullOffset: Int
        if let range = joined.range(of: fullText) {
            // The original text (possibly with surrounding whitespace trimmed).
            fullOffset = joined.distance(from: joined.startIndex, to: range.lowerBound)
        } else if joined.trimmingCharacters(in: .whitespaces).count == fullText.count {
            // Same length but different characters (Simplified <-> Traditional Chinese
            // conversion): map one to one.
            fullOffset = joined.prefix(while: { $0.isWhitespace }).count
        } else {
            return nil
        }
        let offset = fullOffset + fullText.distance(from: fullText.startIndex, to: pieceRange.lowerBound)
        let characters = Array(displayedText)
        let displayedCount = characters.count

        // Shift word spans into displayedText's own coordinate space, dropping any word that
        // falls entirely outside the displayed slice and clipping one that straddles the edge.
        let shifted: [WordSpan] = spans.compactMap { span in
            let lo = max(span.charRange.lowerBound - offset, 0)
            let hi = min(span.charRange.upperBound - offset, displayedCount)
            guard lo < hi else { return nil }
            // Text comes from what's displayed, so a clipped "(yeah" draws as just "yeah".
            return WordSpan(text: String(characters[lo..<hi]), charRange: lo..<hi,
                             startTimeMS: span.startTimeMS, durationMS: span.durationMS)
        }
        guard !shifted.isEmpty else { return nil }

        self.wordSpans = shifted
        self.displayedText = displayedText
    }

    /// Linear 0...1 sweep progress through `wordSpans[index]` at `time`. 0 before it starts,
    /// 1 once it's finished.
    func progress(forWordAt index: Int, time: TimeInterval) -> Double {
        let span = wordSpans[index]
        guard span.durationMS > 0 else { return time >= span.startTimeMS ? 1 : 0 }
        return min(max((time - span.startTimeMS) / span.durationMS, 0), 1)
    }

    /// `displayedText` with every word's own range made fully transparent -- every word gets
    /// its own overlay layer pair for as long as this line is current (see
    /// LyricsNSScrollView's per-word setup), so primaryLabel itself never needs to show them;
    /// only whitespace between words (invisible either way) is left at its plain color. This
    /// doesn't change as time passes, so it only needs computing once, not every tick.
    func baseAttributedString(font: NSFont, alignment: NSTextAlignment) -> NSAttributedString {
        // An attributed string replaces the label's own alignment, so carry it over.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        let result = NSMutableAttributedString(string: displayedText, attributes: [
            .font: font,
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ])
        for span in wordSpans {
            guard let nsRange = nsRange(for: span.charRange) else { continue }
            result.addAttribute(.foregroundColor, value: NSColor.white.withAlphaComponent(0), range: nsRange)
        }
        return result
    }

    func nsRange(for charRange: Range<Int>) -> NSRange? {
        guard let lower = displayedText.index(displayedText.startIndex, offsetBy: charRange.lowerBound, limitedBy: displayedText.endIndex),
              let upper = displayedText.index(displayedText.startIndex, offsetBy: charRange.upperBound, limitedBy: displayedText.endIndex)
        else { return nil }
        return NSRange(lower..<upper, in: displayedText)
    }
}

/// Calls `onTick` once per display refresh. Owns a CADisplayLink, which retains its target, so
/// the owner must call `stop()` when its view goes away (see dismantleNSView) or it never frees.
@MainActor
final class LyricWordHighlightDriver: NSObject {
    private var displayLink: CADisplayLink?
    private let onTick: @MainActor () -> Void
    private weak var view: NSView?
    private var occlusionObserver: NSObjectProtocol?
    /// What the owner asked for; the link also stays paused while the window can't be seen.
    private var requestedPaused = true

    init(view: NSView, onTick: @escaping @MainActor () -> Void) {
        self.onTick = onTick
        self.view = view
        super.init()
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
        // A window that is covered, minimized or on another Space drops `.visible` from its
        // occlusion state but keeps its display link running, so it would otherwise keep waking
        // up every frame for lyrics nobody can see.
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let window = note.object as? NSWindow, window === self.view?.window else { return }
                self.applyPause()
            }
        }
    }

    private var isWindowVisible: Bool {
        // No window yet (not attached) counts as visible, so setup order can't strand the link.
        view?.window?.occlusionState.contains(.visible) ?? true
    }

    private func applyPause() {
        displayLink?.isPaused = requestedPaused || !isWindowVisible
    }

    /// Paused whenever nothing needs animating (not playing, or the active line has no word
    /// timings) or the window isn't visible, so an idle fullscreen window isn't waking up 60
    /// times a second.
    var isPaused: Bool {
        get { displayLink?.isPaused ?? true }
        set {
            requestedPaused = newValue
            applyPause()
        }
    }

    func stop() {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        onTick()
    }
}
#endif
