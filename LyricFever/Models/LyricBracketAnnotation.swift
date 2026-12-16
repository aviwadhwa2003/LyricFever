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
/// as a smaller annotation line instead of jammed inline with the main lyric. Only meaningful
/// when there's no translation already using that secondary-line slot.
func extractBracketAnnotation(from text: String) -> (main: String, annotation: String, position: AnnotationPosition)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)

    if trimmed.hasPrefix("("), let closeIdx = trimmed.firstIndex(of: ")") {
        let afterOpen = trimmed.index(after: trimmed.startIndex)
        let annotation = String(trimmed[afterOpen..<closeIdx]).trimmingCharacters(in: .whitespaces)
        let remainder  = String(trimmed[trimmed.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
        if !annotation.isEmpty, !remainder.isEmpty {
            return (remainder, annotation, .above)
        }
    }

    if trimmed.hasSuffix(")"), let openIdx = trimmed.lastIndex(of: "("), openIdx != trimmed.startIndex {
        let beforeClose = trimmed.index(before: trimmed.endIndex)
        let annotation  = String(trimmed[trimmed.index(after: openIdx)..<beforeClose]).trimmingCharacters(in: .whitespaces)
        let remainder   = String(trimmed[..<openIdx]).trimmingCharacters(in: .whitespaces)
        if !annotation.isEmpty, !remainder.isEmpty {
            return (remainder, annotation, .below)
        }
    }

    return nil
}
