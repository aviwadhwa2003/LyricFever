//
//  LyricBracketAnnotation.swift
//  Lyric Fever
//
//  Shared by the macOS and tvOS lyric views.
//

import Foundation

enum AnnotationPosition { case above, below }

/// A lyric line that starts or ends with a parenthesized aside -- e.g. "(background vocals)
/// stay with me" or "I'm alright now (yeah yeah)" -- reads better with that aside split out
/// as a smaller annotation line instead of jammed inline with the main lyric. With a translation
/// on, the aside stays in the original language and only the main text is translated.
func extractBracketAnnotation(from text: String) -> (main: String, annotation: String, position: AnnotationPosition)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)

    // Japanese and Chinese lyrics often use the full-width pair, （ ）.
    let openers: Set<Character> = ["(", "（"]
    let closers: Set<Character> = [")", "）"]

    if let first = trimmed.first, openers.contains(first), let closeIdx = trimmed.firstIndex(where: closers.contains) {
        let afterOpen = trimmed.index(after: trimmed.startIndex)
        let annotation = String(trimmed[afterOpen..<closeIdx]).trimmingCharacters(in: .whitespaces)
        let remainder  = String(trimmed[trimmed.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
        if !annotation.isEmpty, !remainder.isEmpty {
            return (remainder, matchingCapital(of: remainder, in: annotation), .above)
        }
    }

    if let last = trimmed.last, closers.contains(last), let openIdx = trimmed.lastIndex(where: openers.contains),
       openIdx != trimmed.startIndex {
        let beforeClose = trimmed.index(before: trimmed.endIndex)
        let annotation  = String(trimmed[trimmed.index(after: openIdx)..<beforeClose]).trimmingCharacters(in: .whitespaces)
        let remainder   = String(trimmed[..<openIdx]).trimmingCharacters(in: .whitespaces)
        if !annotation.isEmpty, !remainder.isEmpty {
            return (remainder, matchingCapital(of: remainder, in: annotation), .below)
        }
    }

    return nil
}

/// An aside starts with a capital when the main lyric does: "Stay with me (yeah)" gets "Yeah".
private func matchingCapital(of main: String, in annotation: String) -> String {
    guard main.first(where: \.isLetter)?.isUppercase == true,
          let first = annotation.firstIndex(where: \.isLetter)
    else { return annotation }
    return annotation.replacingCharacters(in: first...first, with: annotation[first].uppercased())
}

/// The part of a line that gets translated: the line without its leading or trailing aside.
func translationSourceText(for text: String) -> String {
    extractBracketAnnotation(from: text)?.main ?? text
}

/// Puts the (untranslated) aside of `original` back around a translation of its main text, for
/// the places that show a single string (menu bar, karaoke).
func translationWithAside(of original: String, translatedMain: String) -> String {
    guard let extracted = extractBracketAnnotation(from: original) else { return translatedMain }
    switch extracted.position {
    case .above: return "(\(extracted.annotation)) \(translatedMain)"
    case .below: return "\(translatedMain) (\(extracted.annotation))"
    }
}
