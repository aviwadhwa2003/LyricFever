//
//  NonScrollableScrollView.swift
//  Lyric Fever
//
//  The scroll view behind the fullscreen lyrics: scrolled only by the app.
//

#if os(macOS)
import AppKit

/// The view only ever scrolls programmatically (to centre the active line). Every route a
/// person could scroll it by is swallowed here: trackpad / Magic Mouse / touch-screen
/// scrolling and momentum (all delivered as scroll-wheel events), swipe and pinch gestures,
/// and the keyboard scroll commands (arrows, space, page up/down, home/end).
final class NonScrollableScrollView: NSScrollView {
    let lyricsView = LyricsDocumentView()
    var style = LyricsStyle()
    /// When set (the portrait layout), lines are anchored from the top instead of 38% down: the line
    /// before the current one is the first row, this far below the pane's top, and the current one
    /// follows it. The gap under the header stays fixed however tall the window gets.
    var topAnchorOffset: CGFloat?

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
    }

    /// Puts a line's lyric at the anchor. When `animated`, the lines travel there one after another.
    func center(onLine index: Int, animated: Bool) {
        guard lyricsView.lines.indices.contains(index) else { return }
        lyricsView.layoutSubtreeIfNeeded()

        let line = lyricsView.lines[index]
        let paneHeight = contentView.bounds.height
        let wanted: CGFloat
        if let topAnchorOffset {
            // With nothing before the first line, leave the room one row would take.
            let rowTop = index >= 1
                ? lyricsView.lines[index - 1].frame.minY + lyricsView.lines[index - 1].lastRowTop
                : line.frame.minY - LyricCellView.portraitRowLead(style: style)
            wanted = rowTop - topAnchorOffset
        } else {
            wanted = line.frame.minY + line.anchorMidY - paneHeight * style.anchorFraction
        }
        let target = max(0, min(wanted, lyricsView.frame.height - paneHeight))
        let delta = target - contentView.bounds.origin.y

        contentView.scroll(to: NSPoint(x: 0, y: target))
        reflectScrolledClipView(contentView)

        // Not for a jump of more than a screen (scrubbing, skipping far): the lines would fly across.
        // A "screen" is at least 700pt: in a short pane one wrapped line can be taller than the pane.
        guard animated, abs(delta) > 1, abs(delta) <= max(paneHeight, 700) else { return }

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
