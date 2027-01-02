import AppKit

enum MenubarText {
    static let lengths = Array(stride(from: 10, through: 60, by: 10))

    // AppKit doesn't report how much room other status items leave. Reserve at
    // least half of the space to the right of a notch for other items and use
    // the narrowest screen, since the same title appears on every display.
    @MainActor static var widthBudget: CGFloat {
        NSScreen.screens.map { screen in
            let right = screen.auxiliaryTopRightArea?.width ?? screen.frame.width / 2
            return min(screen.frame.width / 4, right / 2) - 16
        }.min() ?? 300
    }

    static func fitted(_ title: String, limit: Int, width: CGFloat, font: NSFont) -> String? {
        let line = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !line.isEmpty, limit > 0 else { return nil }
        func fits(_ candidate: String) -> Bool {
            ceil((candidate as NSString).size(withAttributes: [.font: font]).width) <= width
        }
        // Work in Characters to keep combining marks and emoji sequences intact.
        let prefix = line.prefix(min(limit, 60))
        if prefix.endIndex == line.endIndex, fits(line) { return line }
        var lower = 1
        var upper = prefix.count
        var best: String?
        while lower <= upper {
            let mid = (lower + upper) / 2
            let candidate = prefix.prefix(mid).trimmingCharacters(in: .whitespaces) + "…"
            if fits(candidate) {
                best = candidate
                lower = mid + 1
            } else {
                upper = mid - 1
            }
        }
        return best
    }
}
