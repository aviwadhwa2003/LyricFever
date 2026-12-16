//
//  TranslationSessionRequest.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-04.
//

import Translation

extension TranslationSession.Request {
    init(lyric: LyricLine) {
        // A leading or trailing "(aside)" is shown untranslated, so only the rest is translated.
        self.init(sourceText: translationSourceText(for: lyric.words), clientIdentifier: lyric.id.uuidString)
    }
}
