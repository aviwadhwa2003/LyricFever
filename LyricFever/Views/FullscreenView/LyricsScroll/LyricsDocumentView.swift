//
//  LyricsDocumentView.swift
//  Lyric Fever
//
//  Stacks the lines top to bottom, positioning them by frame.
//

#if os(macOS)
import AppKit

final class LyricsDocumentView: NSView {
    override var isFlipped: Bool { true }

    private(set) var lines: [LyricCellView] = []
    /// Space above the first line and below the last, so either can reach the anchor.
    var verticalPadding: CGFloat = 0

    func replaceLines(count: Int, style: LyricsStyle) {
        lines.forEach { $0.removeFromSuperview() }
        lines = (0..<count).map { _ in LyricCellView(style: style) }
        lines.forEach(addSubview)
        needsLayout = true
    }

    /// Adds or drops lines at the end, keeping the rest with their opacity, blur and size.
    func resizeLines(count: Int, style: LyricsStyle) {
        while lines.count > count { lines.removeLast().removeFromSuperview() }
        while lines.count < count {
            let line = LyricCellView(style: style)
            addSubview(line)
            lines.append(line)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        var y = verticalPadding
        for line in lines {
            let height = line.height(forWidth: bounds.width)
            line.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
    }

    func totalHeight(forWidth width: CGFloat) -> CGFloat {
        lines.reduce(2 * verticalPadding) { $0 + $1.height(forWidth: max(0, width)) }
    }
}
#endif
