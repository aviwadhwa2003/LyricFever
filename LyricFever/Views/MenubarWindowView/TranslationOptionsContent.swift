//
//  TranslationOptionsContent.swift
//  Lyric Fever
//
//  Shared translation / romanization menu contents (menubar).
//

import SwiftUI
import Translation

struct TranslationOptionsContent: View {
    @Environment(\.openURL) var openURL
    @Environment(ViewModel.self) var viewmodel
    let supportedLanguages: [Locale.Language]

    var body: some View {
        @Bindable var viewmodel = viewmodel
        Section("Translation Options") {
            if viewmodel.userDefaultStorage.translate {
                // Waiting here whenever the translate button shows loading, so the two agree
                if viewmodel.isSearching && !viewmodel.translationExists {
                    Text("Searching for Lyrics...")
                } else if viewmodel.isFetchingTranslation {
                    Text("Translating...")
                } else if viewmodel.translationExists {
                    Text("Translated Lyrics 😃")
                } else {
                    Text("No Translation ☹️")
                    Button("Translation Help") {
                        openURL(URL(string: "https://aviwadhwa.com/TranslationHelp")!)
                    }
                }
            }
            
            Toggle("Translate To \(viewmodel.userLocaleLanguageString)", isOn: $viewmodel.userDefaultStorage.translate)
            .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
            Divider()
        }
        let translationSourceLanguagePickerBinding = Binding<String?> (
           get: {
               return viewmodel.translationSourceLanguage?.maximalIdentifier
           },
           set: {
               if let localeIdentifier = $0 {
                   viewmodel.translationSourceLanguage = Locale.Language(identifier: localeIdentifier)
               } else {
                   viewmodel.translationSourceLanguage = nil
               }
               guard let trackID = viewmodel.currentlyPlaying else {
                   print("Translationg: ignoring source language change: nil currentlyPlaying")
                   return
               }
               guard let translationSourceLanguage = viewmodel.translationSourceLanguage else {
                   print("Translation: source language change: nil source language, deleting existing pair")
                   viewmodel.deleteSongLocalePairing(trackID: trackID)
                   return
               }
               let localeIdentifier = translationSourceLanguage.maximalIdentifier
//               guard let localeIdentifier = translationSourceLanguage.maximalIdentifier else {
//                   print("Translation: ignoring source language change: nil locale identifier")
//                   return
//               }
               print("Translation: Source language changed. Saving new pair (\(trackID),\(localeIdentifier))  to coredata")
               let newSongToLocaleMapping = SongToLocale(context: viewmodel.coreDataContainer.viewContext)
               newSongToLocaleMapping.id = trackID
               newSongToLocaleMapping.locale = localeIdentifier
               do {
                   try viewmodel.coreDataContainer.viewContext.save()
                   print("Translation: Successfully saved locale \(String(describing: newSongToLocaleMapping.locale)) for trackID \(trackID)")
               } catch {
                   print("Translation: Couldn't save locale mapping to CoreData: \(error)")
               }
           }
       )
        Section("Translation Settings for This Song") {
            Picker("Source Language", selection: translationSourceLanguagePickerBinding) {
                Text("Auto").tag(nil as String?)
                ForEach(supportedLanguages, id: \.maximalIdentifier) { language in
                    Text(Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.maximalIdentifier).tag(language.maximalIdentifier)
                }
            }
        }
//        .onChange(of: viewmodel.translationSourceLanguage) {
//        }
        Section("Translation Settings for All Songs") {
            Picker("Target Language", selection: $viewmodel.userDefaultStorage.translationTargetLanguageIdentifier) {
                Text("System (\(viewmodel.systemLocaleString))").tag(nil as String?)
                ForEach(supportedLanguages, id: \.maximalIdentifier) { language in
                    Text(Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.maximalIdentifier).tag(language.maximalIdentifier)
                }
            }
        }
        Section("Transliteration Options") {
            Toggle("Romanize", isOn: $viewmodel.userDefaultStorage.romanize)
//            Toggle("Romanize Song Details", isOn: $viewmodel.userDefaultStorage.romanizeMetadata)
//                .disabled(!viewmodel.userDefaultStorage.romanize)
            Picker("Chinese Conversion", selection: $viewmodel.userDefaultStorage.chinesePreference) {
                ForEach(ChineseConversion.allCases) { conversionCase in
                    Text(conversionCase.description).tag(conversionCase.rawValue)
                }
            }
        }
    }
}
