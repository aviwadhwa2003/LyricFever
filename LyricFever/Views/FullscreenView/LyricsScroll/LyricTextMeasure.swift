//
//  LyricTextMeasure.swift
//  Lyric Fever
//
//  How tall a wrapped label needs to be.
//

#if os(macOS)
import AppKit

enum LyricTextMeasure {
    static func height(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ceil(font.pointSize * 1.4) }
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        // NSTextField insets its text 2pt per side, so it wraps 4pt narrower than its frame.
        let container = NSTextContainer(size: NSSize(width: max(width - 4, 1), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)

        // NSLayoutManager holds its storage unretained, so it must outlive these calls.
        return withExtendedLifetime(storage) {
            let glyphRange = layoutManager.glyphRange(for: container)   // force layout
            let usedHeight = layoutManager.usedRect(for: container).height
            // A label draws only the rows that fit fully in its frame, giving each the font's full
            // line height. TextKit's rect for the last row can be a few points shorter than that
            // (a final row like "문에" measured 52.5 against 60), which left the last row out.
            var lastRowTop: CGFloat = 0
            if glyphRange.length > 0 {
                lastRowTop = layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphRange) - 1,
                                                            effectiveRange: nil).minY
            }
            let rowHeight = ceil(layoutManager.defaultLineHeight(for: font))
            // 2pt of slack: the label's own rounding can come out a point or two taller still.
            return max(ceil(usedHeight), ceil(lastRowTop + rowHeight), ceil(font.pointSize * 1.2),
                       labelHeight(text, font: font, width: width)) + 2
        }
    }

    /// The height a label asks for. Its rows come out a point taller than TextKit's default line
    /// height (24 against 23 at 19.8pt), which adds up over several rows.
    private static func labelHeight(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        let cell = NSTextFieldCell(textCell: text)
        cell.font = font
        cell.wraps = true
        cell.lineBreakMode = .byWordWrapping
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height)
    }
}
#endif
