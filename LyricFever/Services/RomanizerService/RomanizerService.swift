//
//  RegularRomanizer.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//


//
//  RegularRomanizer.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-18.
//

import NaturalLanguage
import Mecab_Swift
import IPADic
import OpenCC

class RomanizerService {
    private static func generateJapaneseRomanizedString(_ string: String) -> String? {
        let ipadic=IPADic()
        let ipadicTokenizer = try? Tokenizer(dictionary: ipadic)
        guard let romajiTokens = ipadicTokenizer?.tokenize(text: string, transliteration: .romaji) else {
            return nil
        }
        let romanized = romajiTokens.map{$0.reading}.joined()
        //hachimitsu ha kuma no dai kōbutsu desu 。
        return romanized
    }
    static func generateRomanizedLyric(_ lyric: LyricLine) -> String? {
        print("Generating Romanized String for lyric \(lyric.words)")
        if let language = NLLanguageRecognizer.dominantLanguage(for: lyric.words), language == .japanese {
            return generateJapaneseRomanizedString(lyric.words)
        } else {
            return lyric.words.applyingTransform(.toLatin, reverse: false)
        }
    }
    
    static func generateRomanizedString(_ string: String) -> String? {
        print("Generating Romanized String for string \(string)")
        if let language = NLLanguageRecognizer.dominantLanguage(for: string), language == .japanese {
            return generateJapaneseRomanizedString(string)
        } else {
            return string.applyingTransform(.toLatin, reverse: false)
        }
    }


    // SwiftyOpenCC never frees a converter or its dictionaries, so releasing one saves no memory
    // and creating another loads them again. Keep one per style.
    @MainActor private static var chineseConverters: [ChineseConversion: ChineseConverter] = [:]

    @MainActor static func generateChineseConversion(_ lyrics: [LyricLine], to style: ChineseConversion) -> [String] {
        let options: ChineseConverter.Options
        switch style {
            case .none: return []
            case .simplified: options = [.simplify]
            case .traditionalNeutral: options = [.traditionalize]
            case .traditionalTaiwan: options = [.traditionalize, .twStandard, .twIdiom]
            case .traditionalHK: options = [.traditionalize, .hkStandard]
        }
        do {
            let converter = try chineseConverters[style] ?? ChineseConverter(options: options)
            chineseConverters[style] = converter
            return lyrics.map { converter.convert($0.words) }
        } catch {
            print("RomanizerService: Chinese conversion error: \(error)")
            return []
        }
    }
}
