//
//  LyricWordSyncHost.swift
//  Lyric Fever
//
//  Written for Lyric Fever. Hosts LyricsX's `SyncedLyricsLineContentLayer` (the CALayer line
//  renderer in this folder) over one label of a lyric cell and feeds it the song position.
//

#if os(macOS)
import AppKit

/// A layer-hosting, flipped view: `LineTextLayout` produces y-down coordinates, and only AppKit
/// knows which layers in the ancestry carry `isGeometryFlipped` (the same reason LyricsX hosts its
/// line in a view of its own), so the orientation is handed to AppKit here.
@MainActor
final class LyricWordSyncHost: NSView {
    let highlight: LyricWordHighlight
    /// Which label this sits over (the lyric itself or its split-out bracketed aside).
    let isAnnotation: Bool
    /// The width the text was laid out for; a different width needs a new layout.
    let layoutWidth: CGFloat
    private let contentLayer = AppleMusicLyrics.SyncedLyricsLineContentLayer()
    private let lineStartMS: TimeInterval

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Nil when the line's word timing can't be used (see `LyricWordHighlight.synchronizedTiming`).
    init?(highlight: LyricWordHighlight, isAnnotation: Bool, font: NSFont, alignment: NSTextAlignment,
          width: CGFloat, contentsScale: CGFloat) {
        guard let timing = highlight.synchronizedTiming(), width > 0 else { return nil }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        let attributed = NSAttributedString(string: highlight.displayedText, attributes: [
            .font: font, .foregroundColor: NSColor.white, .paragraphStyle: paragraph,
        ])
        // The cell's label wraps 4pt narrower than its frame (NSTextField's own text inset).
        guard let layout = AppleMusicLyrics.LineTextLayout.build(
            attributed: attributed, content: highlight.displayedText, wordTimings: [],
            synchronizedTextTiming: timing, lineDuration: timing.duration, textWidth: max(width - 4, 1)
        ) else { return nil }

        self.highlight = highlight
        self.isAnnotation = isAnnotation
        self.layoutWidth = width
        self.lineStartMS = highlight.lineStartMS
        super.init(frame: .zero)

        let root = AppleMusicLyrics.NoAnimationLayer()
        root.masksToBounds = false
        layer = root
        wantsLayer = true
        // The root's flag is AppKit's alone; the content layer sits under it and must not flip again.
        contentLayer.isGeometryFlipped = false
        contentLayer.contentsScale = contentsScale
        contentLayer.rebuild(with: layout, contentsScale: contentsScale)
        root.addSublayer(contentLayer)
        place(at: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Puts the text exactly over `labelFrame`'s text (the layer is bigger than the text by its
    /// outset, so the lift, swell and glow aren't clipped).
    func place(at origin: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayer.frame = CGRect(origin: CGPoint(x: -contentLayer.textOutset.width + 2,
                                                    y: -contentLayer.textOutset.height),
                                    size: contentLayer.bounds.size)
        CATransaction.commit()
    }

    var isHighlighted: Bool { contentLayer.isHighlighted }

    /// The colour of the line while it isn't the selected one. The cell already dims every
    /// non-current line itself, so this is plain white: the layer then looks exactly like the
    /// label it replaces, and selecting the line eases from there into the dimmer unsung colour
    /// while the cell brightens, instead of dropping to unsung-colour-times-cell-dimming first.
    func useCellDimmingForDeselectedLine() {
        contentLayer.deselectedColor = CGColor(gray: 1, alpha: 1)
    }

    func setHighlighted(_ highlighted: Bool, animated: Bool) {
        contentLayer.setHighlighted(
            highlighted,
            animatedWith: animated ? AppleMusicLyrics.LineSelectionPlan.springTiming : nil)
    }

    func update(songTimeMS: TimeInterval, isPlaying: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayer.update(elapsedTime: (songTimeMS - lineStartMS) / 1000, fillFraction: 0, isPlaying: isPlaying)
        CATransaction.commit()
    }
}
#endif
