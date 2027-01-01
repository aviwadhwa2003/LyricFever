//
//  NonScrollableScrollView.swift
//  Lyric Fever
//
//  The scroll view behind the fullscreen lyrics: given what to show, and scrolled only by the app.
//

#if os(macOS)
import AppKit

/// Everything the lyrics view shows.
struct LyricsViewState {
    var lyrics: [LyricLine] = []
    var lines: [LyricLineContent] = []
    var currentIndex: Int?
    var showsTranslations = false
    /// Space above the first line and below the last.
    var padding: CGFloat = 0
}

/// The view only ever scrolls programmatically (to centre the active line). Every route a
/// person could scroll it by is swallowed here: trackpad / Magic Mouse / touch-screen
/// scrolling and momentum (all delivered as scroll-wheel events), swipe and pinch gestures,
/// and the keyboard scroll commands (arrows, space, page up/down, home/end).
final class NonScrollableScrollView: NSScrollView {
    let lyricsView = LyricsDocumentView()
    var style = LyricsStyle()
    /// What was last applied, to compare the next state against.
    private var state = LyricsViewState()
    /// Set by a new song, until the first scroll after it.
    private var needsPrePosition = false

    /// The lyrics view on screen, for `recede`: SwiftUI no longer updates a view it is removing.
    static weak var current: NonScrollableScrollView?
    /// Set by hiding the lyrics, so the view that next shows them grows back in.
    private static var hidden = false
    private var needsGrowBack = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = false
        hasHorizontalScroller = false
        drawsBackground = false
        verticalScrollElasticity = .none
        horizontalScrollElasticity = .none
        allowsMagnification = false
        usesPredominantAxisScrolling = true
        documentView = lyricsView
        // Keeps the lines' width in step with the window.
        contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipViewResized),
                                               name: NSView.frameDidChangeNotification, object: contentView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Called by the view that is being created.
    func becomeCurrent() {
        Self.current = self
        wantsLayer = true
        needsGrowBack = Self.hidden
        Self.hidden = false
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if needsGrowBack, newSize.width > 0, newSize.height > 0 {
            needsGrowBack = false
            recede(hiding: false)
        }
    }

    /// Shrinks the lyrics toward their centre, "into" the window, as they hide, and back as they show.
    /// Core Animation does this to the drawn layers: scaling the view from SwiftUI drew every glyph
    /// again on each frame and dropped frames.
    func recede(hiding: Bool) {
        Self.hidden = hiding
        guard let layer, bounds.width > 0 else { return }
        let scale: CGFloat = 0.94
        // The layer scales about its origin, so move it back by half of what it loses.
        var small = CATransform3DMakeTranslation(bounds.midX * (1 - scale), bounds.midY * (1 - scale), 0)
        small = CATransform3DScale(small, scale, scale, 1)
        let animation = CABasicAnimation(keyPath: "sublayerTransform")
        // From wherever it is, if the last one is still running.
        let onScreen = layer.animation(forKey: "recede") != nil ? layer.presentation()?.sublayerTransform : nil
        animation.fromValue = onScreen ?? (hiding ? CATransform3DIdentity : small)
        animation.toValue = hiding ? small : CATransform3DIdentity
        // The same timing as the blur and fade (see the lyrics' transition).
        animation.duration = hiding ? 0.2 : 0.35
        animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + (hiding ? 0.02 : 0.1)
        animation.timingFunction = hiding ? CAMediaTimingFunction(name: .easeInEaseOut)
                                          : CAMediaTimingFunction(controlPoints: 0.25, 0.6, 0.3, 1)
        animation.fillMode = hiding ? .both : .backwards
        animation.isRemovedOnCompletion = !hiding
        layer.add(animation, forKey: "recede")
    }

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

// MARK: - Applying a new state

extension NonScrollableScrollView {
    /// Shows `new`, animating from what is on screen according to what changed.
    func apply(_ new: LyricsViewState) {
        let old = state
        state = new

        let newSong = new.lyrics != old.lyrics
        let textChanged = new.lines != old.lines
        let indexChanged = new.currentIndex != old.currentIndex
        /// The first line became current, or the view opened mid-song.
        let started = old.currentIndex == nil && new.currentIndex != nil
        let needsRefresh = newSong || textChanged || indexChanged

        lyricsView.verticalPadding = new.padding

        // Only translations toggling: remember where everything is, to animate from.
        let translationsToggled = !newSong && !indexChanged
            && new.showsTranslations != old.showsTranslations
        let before = translationsToggled ? translationSnapshot() : nil

        if newSong {
            needsPrePosition = true
            lyricsView.replaceLines(count: new.lines.count, style: style)
        }
        if needsRefresh {
            let animated = !newSong && !started
            for (i, (line, content)) in zip(lyricsView.lines, new.lines).enumerated() {
                line.show(content, style: style)
                line.focus(LyricLineFocus(index: i, current: new.currentIndex),
                           animated: animated)
            }
            lyricsView.needsLayout = true
        }
        syncDocumentFrame()

        // A change of layout alone is corrected before AppKit draws, so there is no visible jump.
        let movedToNewLine = indexChanged && new.currentIndex != nil
        if needsRefresh, !movedToNewLine, !newSong {
            lyricsView.layoutSubtreeIfNeeded()
            if let index = new.currentIndex {
                center(onLine: index, animated: false)
            }
            // Before the first line, the first line is the anchor.
            if let before {
                animateTranslations(from: before, anchor: new.currentIndex ?? 0)
            }
        }

        // Scroll after layout has settled.
        DispatchQueue.main.async { [self] in
            syncDocumentFrame()   // again, now that the real dimensions are known
            if let index = new.currentIndex {
                needsPrePosition = false
                // Jump straight there when the lyrics just arrived or we start far down the song:
                // animating from the top would send every line up the screen.
                center(onLine: index, animated: !(newSong || (started && index > 1)))
            } else if needsPrePosition, !lyricsView.lines.isEmpty {
                // New song, nothing sung yet: rest the first line where it will be when it starts.
                layoutSubtreeIfNeeded()
                syncDocumentFrame()
                guard contentView.bounds.width > style.trailingInset else { return }
                needsPrePosition = false
                center(onLine: 0, animated: false)
            }
        }
    }
}

// MARK: - Layout and scrolling

extension NonScrollableScrollView {
    /// Matches the lines' frame to the pane's width and their total height.
    func syncDocumentFrame() {
        let width = contentView.bounds.width
        guard width > 0 else { return }
        let columnWidth = width - style.trailingInset
        let frame = NSRect(x: 0, y: 0, width: columnWidth, height: lyricsView.totalHeight(forWidth: columnWidth))
        if lyricsView.frame != frame {
            lyricsView.frame = frame
            lyricsView.needsLayout = true
            reflectScrolledClipView(contentView)
        }
    }

    @objc fileprivate func clipViewResized(_: Notification) {
        syncDocumentFrame()
        // Lines rewrap at a new width, which moves the current one.
        center(onLine: state.currentIndex ?? 0, animated: false)
    }

    /// Puts a line's lyric at the anchor. When `animated`, the lines travel there one after another.
    func center(onLine index: Int, animated: Bool) {
        guard lyricsView.lines.indices.contains(index) else { return }
        lyricsView.layoutSubtreeIfNeeded()

        let line = lyricsView.lines[index]
        let paneHeight = contentView.bounds.height
        let wanted = line.frame.minY + line.anchorMidY - paneHeight * style.anchorFraction
        let target = max(0, min(wanted, lyricsView.frame.height - paneHeight))
        let delta = target - contentView.bounds.origin.y

        contentView.scroll(to: NSPoint(x: 0, y: target))
        reflectScrolledClipView(contentView)

        // Not for a jump of more than a screen (scrubbing, skipping far): the lines would fly across.
        guard animated, abs(delta) > 1, abs(delta) <= paneHeight else { return }

        let first = max(0, index - style.animatedNeighbours)
        let last = min(lyricsView.lines.count - 1, index + style.animatedNeighbours)
        // The outgoing line leads, and lines further in the direction of travel start later.
        let leader = delta > 0 ? max(first, index - 1) : min(last, index + 1)
        for i in first...last {
            guard let layer = lyricsView.lines[i].layer else { continue }
            let linesBehind = delta > 0 ? i - leader : leader - i
            LyricAnimations.scroll(layer, from: delta, delay: LyricAnimations.staggerDelay(linesBehind: linesBehind))
        }
    }

    // MARK: Gliding when translations are shown or hidden

    /// Where every line and translation was, taken before a refresh.
    struct TranslationSnapshot {
        let originY: CGFloat
        let lines: [(top: CGFloat, translation: LyricCellView.TranslationSnapshot?)]
    }

    func translationSnapshot() -> TranslationSnapshot {
        lyricsView.layoutSubtreeIfNeeded()
        return TranslationSnapshot(originY: contentView.bounds.origin.y,
                                   lines: lyricsView.lines.map { ($0.frame.minY, $0.translationSnapshot()) })
    }

    /// The anchored lyric stays put; other lines glide from where they were to where they are now,
    /// and every translation fades in or tucks away.
    func animateTranslations(from before: TranslationSnapshot, anchor: Int) {
        guard before.lines.count == lyricsView.lines.count else { return }
        let originY = contentView.bounds.origin.y
        for (i, (line, old)) in zip(lyricsView.lines, before.lines).enumerated() {
            line.animateTranslationChange(from: old.translation)
            guard abs(i - anchor) <= style.animatedNeighbours, let layer = line.layer else { continue }
            let offset = (old.top - before.originY) - (line.frame.minY - originY)
            guard abs(offset) > 0.5 else { continue }
            LyricAnimations.tuck(layer, from: offset, key: "tuckTranslation")
        }
    }
}
#endif
