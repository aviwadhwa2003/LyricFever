import AppKit

@main
struct MenubarChecks {
    @MainActor static func main() {
        let font = NSFont.menuBarFont(ofSize: 0)
        let cases = [
            "", " \n\t", "汉字测试", "this sample\nhas new lines",
            "👨‍👩‍👦‍👦👩🏾‍💻🇿🇦🫡👩🏼‍🎓", "e\u{0301}e\u{0301}b", "تجربة طويلة جدا",
            String(repeating: "中abc🙂", count: 32)
        ]
        let widths: [CGFloat] = [0, 4, 19, 35, 60, 130, 190, 250, 300, 512, 900]
        func measure(_ line: String) -> CGFloat {
            ceil((line as NSString).size(withAttributes: [.font: font]).width)
        }

        var count = 0
        for limit in MenubarText.lengths {
            for width in widths {
                for item in cases {
                    let label = MenubarText.fitted(item, limit: limit, width: width, font: font)
                    let normalized = item.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    if let label {
                        precondition(!normalized.isEmpty && measure(label) <= width)
                        if label != normalized {
                            precondition(label.hasSuffix("…") && (2...limit + 1).contains(label.count))
                            precondition(normalized.hasPrefix(label.dropLast()))
                            precondition(normalized.count > limit || measure(normalized) > width)
                        }
                    } else if !normalized.isEmpty {
                        precondition(measure(normalized) > width)
                        precondition(measure(String(normalized.prefix(1)) + "…") > width)
                    }
                    count += 1
                }
            }
        }
        print("Passed", count, "menu bar cases")
    }
}
