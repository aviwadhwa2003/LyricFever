//
//  TextSimilarity.swift
//  Lyric Fever
//
//  Strict string matching for deciding whether a search result really is the thing we asked for.
//

import Foundation

enum TextSimilarity {
    /// 1 - (Levenshtein distance / longer length), case-insensitive. Stricter than Jaro-Winkler, which
    /// scores two unrelated romanised titles ("Kawaranai kara koso" / "Kinou Karano Eshaku") as ~0.87
    /// because they share a start and a letter pattern.
    static func editSimilarity(_ first: String, _ second: String) -> Double {
        let a = Array(first.lowercased()), b = Array(second.lowercased())
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
    }

    /// True when the two names are the same up to small spelling differences, or one contains the other.
    static func namesMatch(_ first: String, _ second: String, minimum: Double = 0.8) -> Bool {
        guard !first.isEmpty, !second.isEmpty else { return false }
        return first.localizedCaseInsensitiveContains(second)
            || second.localizedCaseInsensitiveContains(first)
            || editSimilarity(first, second) >= minimum
    }
}
