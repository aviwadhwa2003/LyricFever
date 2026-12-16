//
//  SpicyLyricsSettingsView.swift
//  Lyric Fever
//

import SwiftUI

struct SpicyLyricsSettingsView: View {
    @AppStorage(SpicyLyricsProvider.apiKeyDefaultsKey) var apiKey: String = ""

    var body: some View {
        VStack(spacing: 12) {
            Text("SpicyLyrics")
                .font(.system(size: 15, weight: .bold))
            Text("Add your own API key to get word-by-word lyrics from SpicyLyrics. Leave it empty to skip this source.")
                .multilineTextAlignment(.center)
            SecureField("API key", text: $apiKey)
                .frame(width: 300)
            Link("Get an API key", destination: URL(string: "https://developers.spicylyrics.org/dashboard")!)
        }
        .padding(.horizontal)
    }
}
