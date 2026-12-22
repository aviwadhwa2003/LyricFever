//
//  AppleMusicLyricsSettingsView.swift
//  Lyric Fever
//
//  Settings & login view for Apple Music official TTML synchronized lyrics.
//

import SwiftUI
import WebKit

@MainActor
final class AppleMusicWebLoginState: NSObject, ObservableObject {
    @Published var currentURL: URL?
    @Published var detectedToken: String?
    @Published var isPolling = false
    let webView: WKWebView
    private var pollTask: Task<Void, Never>?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        webView.pageZoom = 0.8
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func startPolling() {
        pollTask?.cancel()
        isPolling = true
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.extractTokenFromAllSources()
                if let token = self.detectedToken, !token.isEmpty {
                    self.isPolling = false
                    return
                }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
    }

    func checkCookiesForToken() {
        Task { @MainActor in
            await extractTokenFromAllSources()
        }
    }

    func extractTokenFromAllSources() async {
        // 1. Check WKHTTPCookieStore
        let cookies = await withCheckedContinuation { continuation in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
        if let mutCookie = cookies.first(where: {
            ($0.name == "media-user-token" || $0.name.lowercased().contains("media-user-token")) && !$0.value.isEmpty
        }) {
            detectedToken = mutCookie.value
            return
        }

        // 2. Check MusicKit JS instance, localStorage, and document.cookie inside the WebView
        let js = """
        (function() {
            try {
                if (window.MusicKit && typeof window.MusicKit.getInstance === 'function') {
                    var mk = window.MusicKit.getInstance();
                    if (mk && mk.musicUserToken && mk.musicUserToken.length > 20) {
                        return mk.musicUserToken;
                    }
                }
            } catch (e) {}
            try {
                for (var i = 0; i < localStorage.length; i++) {
                    var k = localStorage.key(i) || '';
                    if (k.indexOf('media-user-token') !== -1 || k.indexOf('music-user-token') !== -1 || k.endsWith('.u')) {
                        var v = localStorage.getItem(k);
                        if (v && v.length > 40) {
                            return v.replace(/^"|"$/g, '');
                        }
                    }
                }
            } catch (e) {}
            try {
                var m = document.cookie.match(/(?:^|;\\s*)media-user-token=([^;]+)/);
                if (m && m[1]) return decodeURIComponent(m[1]);
            } catch (e) {}
            return '';
        })();
        """
        if let result = try? await webView.evaluateJavaScript(js) as? String,
           !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            detectedToken = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

extension AppleMusicWebLoginState: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        currentURL = webView.url
        checkCookiesForToken()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        currentURL = webView.url
        checkCookiesForToken()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

struct AppleMusicWebView: NSViewRepresentable {
    let url: URL
    @ObservedObject var state: AppleMusicWebLoginState

    func makeNSView(context: Context) -> WKWebView {
        if state.webView.url == nil {
            state.webView.load(URLRequest(url: url))
        }
        state.startPolling()
        return state.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: ()) {}
}

struct AppleMusicLyricsSettingsView: View {
    @Environment(ViewModel.self) var viewModel
    @AppStorage("appleMusicMediaUserToken") var appleMusicToken: String = ""
    @AppStorage("appleMusicStorefront") var appleMusicStorefront: String = "us"
    @AppStorage("preferAppleMusicLyrics") var preferAppleMusicLyrics: Bool = true

    @StateObject private var webLoginState = AppleMusicWebLoginState()
    @State private var inputMethod: Int = 0 // 0 = Manual paste, 1 = Web login
    @State private var isVerifying = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var tokenDraft: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "applelogo")
                    .font(.title2)
                Text("Apple Music Synced Lyrics")
                    .font(.title2.bold())
                Spacer()
                if !appleMusicToken.isEmpty {
                    Label("Connected (\(appleMusicStorefront.uppercased()))", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout)
                } else {
                    Label("Not Configured", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
            }

            Toggle("Prefer official Apple Music synced lyrics (TTML)", isOn: $preferAppleMusicLyrics)
                .toggleStyle(.checkbox)

            Picker("", selection: $inputMethod) {
                Text("Paste Token (Recommended)").tag(0)
                Text("Web Login").tag(1)
            }
            .pickerStyle(.segmented)

            if inputMethod == 0 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("How to get your media-user-token:")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. Open music.apple.com in your browser, sign in to your Apple Account, and refresh the page.")
                        Text("2. Open Developer Tools (⌥⌘I) → Application/Storage → Cookies → music.apple.com.")
                        Text("3. Copy the value of media-user-token, paste it below, and click Verify & Save.")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)

                    SecureField("Paste your media-user-token here...", text: $tokenDraft)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 10) {
                        Button("Open Apple Music on the Web") {
                            NSWorkspace.shared.open(URL(string: "https://music.apple.com")!)
                        }
                        Spacer()
                        if !appleMusicToken.isEmpty {
                            Button("Clear Token", role: .destructive) {
                                appleMusicToken = ""
                                tokenDraft = ""
                                statusMessage = String(localized: "Apple Music token cleared.")
                                statusIsError = false
                            }
                        }
                        Button {
                            verifyAndSave(tokenDraft)
                        } label: {
                            if isVerifying {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("Verify & Save")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isVerifying || tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: 8) {
                    AppleMusicWebView(url: URL(string: "https://music.apple.com")!, state: webLoginState)
                        .frame(height: 270)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    HStack {
                        if webLoginState.isPolling {
                            ProgressView().controlSize(.small)
                            Text("Waiting for Apple Music sign-in token...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Sign in above, then click the button to capture your token.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Capture & Verify Token") {
                            Task {
                                await webLoginState.extractTokenFromAllSources()
                                if let detected = webLoginState.detectedToken, !detected.isEmpty {
                                    tokenDraft = detected
                                    verifyAndSave(detected)
                                } else {
                                    statusMessage = String(localized: "No media-user-token detected yet. Make sure you are signed in, or switch to Paste Token.")
                                    statusIsError = true
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isVerifying)
                    }
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(statusIsError ? .red : .green)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Detected Track: \(viewModel.currentlyPlayingName ?? String(localized: "None (start playback in Apple Music)"))")
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Text("Loaded Lines: \(viewModel.currentlyPlayingLyrics.count)")
                        .font(.callout)
                        .foregroundStyle(viewModel.currentlyPlayingLyrics.isEmpty ? .orange : .green)
                }

                HStack {
                    Text("Storefront: \(appleMusicStorefront.uppercased()) · Player: \(viewModel.currentPlayer == .appleMusic ? "Apple Music" : "Spotify")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh Current Track Lyrics") {
                        Task {
                            await testAndRefreshCurrentSong()
                        }
                    }
                    .disabled(appleMusicToken.isEmpty || isVerifying)
                }
            }

            Spacer()
        }
        .padding(24)
        .onAppear {
            tokenDraft = appleMusicToken
        }
        .onDisappear {
            webLoginState.stopPolling()
        }
        .onChange(of: webLoginState.detectedToken) { _, newValue in
            if let newValue, !newValue.isEmpty, newValue != appleMusicToken {
                tokenDraft = newValue
                verifyAndSave(newValue)
            }
        }
    }

    private func verifyAndSave(_ rawToken: String) {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isVerifying = true
        statusMessage = nil

        Task {
            do {
                let storefront = try await viewModel.appleMusicLyricProvider.verifyTokenAndFetchStorefront(mediaUserToken: trimmed)
                appleMusicToken = trimmed
                appleMusicStorefront = storefront
                viewModel.userDefaultStorage.preferAppleMusicLyrics = true
                viewModel.userDefaultStorage.hasOnboarded = true
                statusMessage = String(localized: "Connected to Apple Music (Storefront: \(storefront.uppercased())). Fetching lyrics...")
                statusIsError = false
                await testAndRefreshCurrentSong()
            } catch {
                statusMessage = String(localized: "Verification failed: \(error.localizedDescription)")
                statusIsError = true
            }
            isVerifying = false
        }
    }

    private func testAndRefreshCurrentSong() async {
        if viewModel.currentPlayer == .appleMusic {
            if let name = viewModel.appleMusicPlayer.trackName, !name.isEmpty {
                viewModel.currentlyPlayingName = name
                viewModel.currentlyPlayingArtist = viewModel.appleMusicPlayer.artistName
                viewModel.currentAlbumName = viewModel.appleMusicPlayer.albumName
                if let dur = viewModel.appleMusicPlayer.duration {
                    viewModel.duration = dur
                }
                viewModel.isPlaying = viewModel.appleMusicPlayer.isPlaying
                viewModel.currentlyPlayingAppleMusicPersistentID = viewModel.appleMusicPlayer.persistentID
            } else {
                statusMessage = String(localized: "Could not read current track from Apple Music. Ensure playback is active and Automation permission is granted.")
                statusIsError = true
                return
            }
        }
        do {
            try await viewModel.refreshLyrics()
            let count = viewModel.currentlyPlayingLyrics.count
            if count > 0 {
                statusMessage = String(localized: "Loaded \(count) synced lyric lines!")
                statusIsError = false
            } else {
                statusMessage = String(localized: "Connected to Apple Music, but no synced lyrics were found for the current track.")
                statusIsError = true
            }
        } catch {
            statusMessage = String(localized: "Failed to refresh lyrics: \(error.localizedDescription)")
            statusIsError = true
        }
    }
}
