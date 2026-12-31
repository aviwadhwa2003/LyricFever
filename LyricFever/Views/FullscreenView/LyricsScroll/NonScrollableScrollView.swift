//
//  NonScrollableScrollView.swift
//  Lyric Fever
//
//  The scroll view behind the fullscreen lyrics: given what to show, it follows the song, and
//  steps aside while the person scrolls.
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

/// Clicking a line that can be seen reports it, to play from there.
///
/// The view follows the song by itself. A trackpad or mouse wheel scroll takes over: every line
/// becomes readable until the scrolling stops for `resumeDelay`, then it goes back. Other ways of
/// scrolling are swallowed: swipe and pinch gestures, and the keyboard scroll commands (arrows,
/// space, page up/down, home/end), which the window uses for playback.
final class NonScrollableScrollView: NSScrollView {
    let lyricsView = LyricsDocumentView()
    var style = LyricsStyle()
    /// What was last applied, to compare the next state against.
    private var state = LyricsViewState()
    /// Set by a new song, until the first scroll after it.
    private var needsPrePosition = false
    /// The line last centred on, to tell a step to the next line from a jump.
    private var centredIndex: Int?
    /// Sung lines that a page scroll is moving past, kept visible until it lands.
    private var passedLines: Range<Int> = 0..<0
    /// Whether the person has scrolled away from the current line.
    private var isBrowsing = false
    private var resume: DispatchWorkItem?
    var onSelectLine: (Int) -> Void = { _ in }
    /// The line the mouse went down on.
    private var pressedLine: Int?
    private static let resumeDelay: TimeInterval = 3
    /// Where a page scroll still under way is heading.
    private var pageScrollTarget: CGFloat?
    private var pageScrollID = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = false
        hasHorizontalScroller = false
        drawsBackground = false
        verticalScrollElasticity = .allowed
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

    override var acceptsFirstResponder: Bool { false }
    // Clicks are for a line as a whole, so they come here rather than to its labels.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) {
        pressedLine = line(at: event)
    }
    override func mouseUp(with event: NSEvent) {
        if let index = line(at: event), index == pressedLine {
            select(index)
        }
        pressedLine = nil
    }
    override func scrollWheel(with event: NSEvent) {
        // Fingers resting on the trackpad send events that don't move anything.
        if event.scrollingDeltaY != 0, !lyricsView.lines.isEmpty {
            startBrowsing()
        }
        super.scrollWheel(with: event)
        if isBrowsing { scheduleResume() }
    }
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

        // A new song or a seek is shown at once; moving on to the next line is not, while browsing.
        if newSong || (indexChanged && new.currentIndex != (old.currentIndex ?? -1) + 1) {
            stopBrowsing()
        }

        // Only translations toggling: remember where everything is, to animate from.
        let translationsToggled = !newSong && !indexChanged
            && new.showsTranslations != old.showsTranslations
        let before = translationsToggled ? translationSnapshot() : nil

        if newSong {
            stopPageScroll()
            centredIndex = nil
            passedLines = 0..<0
            needsPrePosition = true
            lyricsView.replaceLines(count: new.lines.count, style: style)
        }
        // Will the scroll below be a page scroll? Lines it passes must stay visible for it. Otherwise
        // any still showing are faded out by `center`, or here if nothing is going to be centred.
        if indexChanged, !newSong, !isBrowsing {
            if let index = new.currentIndex, !(started && index > 1), isJump(to: index) {
                let start = min(centredIndex ?? 0, passedLines.isEmpty ? index : passedLines.lowerBound)
                passedLines = min(start, index)..<index
            } else if new.currentIndex == nil {
                passedLines = 0..<0
            }
        }
        if needsRefresh {
            let animated = !newSong && !started
            for (i, (line, content)) in zip(lyricsView.lines, new.lines).enumerated() {
                line.show(content, style: style)
                line.focus(LyricLineFocus(index: i, current: new.currentIndex, count: new.lines.count),
                           animated: animated, passing: isBrowsing || passedLines.contains(i),
                           sharp: isBrowsing)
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
    }

    /// Whether moving to this line is anything but staying put or stepping to the next one.
    private func isJump(to index: Int) -> Bool {
        // Before the first centring, line 0 counts as the next one.
        index != centredIndex && index != (centredIndex ?? -1) + 1
    }

    // MARK: Clicking

    /// The visible line under the mouse.
    private func line(at event: NSEvent) -> Int? {
        let point = lyricsView.convert(event.locationInWindow, from: nil)
        return lyricsView.lines.firstIndex { $0.frame.contains(point) && $0.alphaValue > 0 }
    }

    private func select(_ index: Int) {
        onSelectLine(index)
        // While browsing, `apply` would leave the view where the person scrolled it.
        if isBrowsing {
            state.currentIndex = index
            resumeFollowing()
        }
    }

    // MARK: Browsing

    private func startBrowsing() {
        guard !isBrowsing else { return }
        isBrowsing = true
        stopPageScroll()
        passedLines = 0..<0
        refocusLines()
    }

    private func stopBrowsing() {
        resume?.cancel()
        resume = nil
        isBrowsing = false
    }

    private func scheduleResume() {
        resume?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.resumeFollowing() }
        resume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resumeDelay, execute: work)
    }

    /// Scrolls back to the current line, hiding the sung ones once it gets there.
    private func resumeFollowing() {
        stopBrowsing()
        let index = state.currentIndex ?? 0
        guard lyricsView.lines.indices.contains(index) else { return }
        passedLines = 0..<(state.currentIndex ?? 0)
        refocusLines()
        centredIndex = state.currentIndex
        let target = scrollTarget(forLine: index)
        if abs(target - contentView.bounds.origin.y) > 1 {
            pageScroll(to: target)
        } else {
            hidePassedLines()
        }
    }

    private func refocusLines() {
        for (i, line) in lyricsView.lines.enumerated() {
            line.focus(LyricLineFocus(index: i, current: state.currentIndex, count: lyricsView.lines.count),
                       animated: true, passing: isBrowsing || passedLines.contains(i), fades: true,
                       sharp: isBrowsing)
        }
    }

    /// The scroll position that puts a line's lyric at the anchor.
    private func scrollTarget(forLine index: Int) -> CGFloat {
        lyricsView.layoutSubtreeIfNeeded()
        let line = lyricsView.lines[index]
        let paneHeight = contentView.bounds.height
        let wanted = line.frame.minY + line.anchorMidY - paneHeight * style.anchorFraction
        return max(0, min(wanted, lyricsView.frame.height - paneHeight))
    }

    /// Fades out the sung lines once nothing is scrolling past them.
    private func hidePassedLines() {
        let passed = passedLines.clamped(to: 0..<lyricsView.lines.count)
        passedLines = 0..<0
        for i in passed {
            lyricsView.lines[i].focus(LyricLineFocus(index: i, current: state.currentIndex, count: lyricsView.lines.count),
                                      animated: true, fades: true)
        }
    }

    /// Puts a line's lyric at the anchor. When `animated`, moving on to the next line sends the lines
    /// there one after another; moving to any other line scrolls the whole page.
    func center(onLine index: Int, animated: Bool) {
        guard lyricsView.lines.indices.contains(index) else { return }
        // The person is in charge of the scroll position; only keep track of where the song is.
        guard !isBrowsing else {
            centredIndex = index
            return
        }
        let target = scrollTarget(forLine: index)
        let paneHeight = contentView.bounds.height
        let newFocus = index != centredIndex
        let jumps = isJump(to: index)
        centredIndex = index

        // Already on its way there: an update in the meantime mustn't cut it short.
        if animated, pageScrollTarget == target { return }
        stopPageScroll()
        let delta = target - contentView.bounds.origin.y

        if animated, jumps, abs(delta) > 1 {
            pageScroll(to: target)
            return
        }
        hidePassedLines()

        contentView.scroll(to: NSPoint(x: 0, y: target))
        reflectScrolledClipView(contentView)

        // The same line, moved more than a pane by a change of layout: nothing to animate.
        guard animated, abs(delta) > 1, newFocus || abs(delta) <= paneHeight else { return }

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

    /// Scrolls the clip view itself, so lines are drawn as they pass.
    private func pageScroll(to target: CGFloat) {
        pageScrollTarget = target
        pageScrollID += 1
        let id = pageScrollID
        let spring = LyricAnimations.scrollSpring()
        contentView.animations["boundsOrigin"] = spring
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = spring.duration
            contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: target))
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // Not if a later scroll has replaced this one.
                guard let self, self.pageScrollID == id else { return }
                self.pageScrollTarget = nil
                self.reflectScrolledClipView(self.contentView)
                self.hidePassedLines()
            }
        })
    }

    /// Holds a page scroll where it is, so that it doesn't carry on over whatever comes next.
    private func stopPageScroll() {
        guard pageScrollTarget != nil else { return }
        pageScrollTarget = nil
        pageScrollID += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            contentView.animator().setBoundsOrigin(contentView.bounds.origin)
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
