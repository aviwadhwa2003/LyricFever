//
//  ApiView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//

import SwiftUI
import SDWebImageSwiftUI

struct ApiView: View {
    @Environment(\.dismiss) var dismiss
    @State private var isShowingDetailView = false
    @AppStorage("spDcCookie") var spDcCookie: String = ""
    @AppStorage("appleMusicMediaUserToken") var appleMusicToken: String = ""
    @AppStorage("appleMusicStorefront") var appleMusicStorefront: String = "us"
    @State var isLoading = false
    @State var errorMessage: String?
    @StateObject var navigationState = NavigationState()
    @StateObject var appleMusicWebState = AppleMusicWebLoginState()
    @State var loginMethod = true
    @State var loggedIn = false
    @State var providerTab: Int = ViewModel.shared.currentPlayer == .appleMusic ? 0 : 1
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if providerTab == 0 {
                StepView(title: "Connect Apple Music Lyrics", description: "Fetch official Apple Music synced TTML lyrics directly without requiring a Spotify login (automatically falls back to LRCLIB, NetEase, Kugou, and QQMusic)")
            } else {
                StepView(title: "Please log into Spotify", description: "I download lyrics from Spotify (and use LRCLIB, NetEase, Kugou, and QQMusic as backups)")
            }

            Picker("", selection: $providerTab) {
                Text("Apple Music Lyrics").tag(0)
                Text("Spotify Lyrics").tag(1)
            }
            .pickerStyle(.segmented)

            if providerTab == 0 {
                Picker("", selection: $loginMethod) {
                    Text("Paste Token (Recommended)").tag(false)
                    Text("Web Login").tag(true)
                }
                .pickerStyle(.segmented)

                if loginMethod {
                    AppleMusicWebView(url: URL(string: "https://music.apple.com")!, state: appleMusicWebState)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .onChange(of: appleMusicWebState.detectedToken) { _, newVal in
                            if let newVal, !newVal.isEmpty {
                                appleMusicToken = newVal
                            }
                        }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Open music.apple.com in your browser, sign in to your Apple Account, and refresh the page.")
                        Text("2. Open Developer Tools (⌥⌘I) → Application/Storage → Cookies → music.apple.com.")
                        Text("3. Copy the media-user-token cookie value and paste it below.")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)

                    SecureField("Paste your media-user-token here...", text: $appleMusicToken)
                        .textFieldStyle(.roundedBorder)
                    Spacer()
                }
            } else {
                Picker("", selection: $loginMethod) {
                    Text("Spotify Login").tag(true)
                    Text("API Key: Advanced").tag(false)
                }
                .pickerStyle(.segmented)
                
                if loginMethod {
                    ZStack {
                        // Blurred web view
                        WebView(request: URLRequest(url: URL(string: "https://accounts.spotify.com/en/login?continue=https%3A%2F%2Fopen.spotify.com%2F")!), navigationState: navigationState)
                            .disabled(loggedIn)
                            .blur(radius: loggedIn ? 15 : 0)
                        
                        if loggedIn {
                            Rectangle()
                                .fill(Color.black.opacity(0.5))
                            
                            VStack {
                                Text("You're Logged In 🙂")
                                    .font(.largeTitle)
                                
                                // Next button centered on the web view
                                Button("Next") {
                                    checkForLogin()
                                }
                                .font(.headline)
                                .controlSize(.large)
                                .buttonStyle(.borderedProminent)
                                Button("Log Out") {
                                    Task {
                                        loggedIn = false
                                        ViewModel.shared.userDefaultStorage.cookie = ""
                                        navigationState.webView.load(URLRequest(url: URL(string: "https://www.spotify.com/logout/")!))
                                        try await Task.sleep(nanoseconds: 2000000000)
                                        navigationState.webView.load(URLRequest(url: URL(string: "https://accounts.spotify.com/en/login?continue=https%3A%2F%2Fopen.spotify.com%2F")!))
                                    }
                                }
                                .font(.headline)
                                .controlSize(.large)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                } else {
                    HStack {
                        Spacer()
                        AnimatedImage(name: "spotifylogin.gif")
                            .resizable()
                        Spacer()
                    }
                    
                    TextField("Enter your SP_DC Cookie Here", text: $spDcCookie)
                }
            }
            
            HStack {
                Button("Back") {
                    dismiss()
                }
                if providerTab == 0 && !loginMethod {
                    Button("Open Apple Music on the Web") {
                        NSWorkspace.shared.open(URL(string: "https://music.apple.com")!)
                    }
                } else if providerTab == 1 && !loginMethod {
                    Button("Open Spotify on the Web") {
                        let url = URL(string: "https://open.spotify.com")!
                        NSWorkspace.shared.open(url)
                    }
                }
                Spacer()
                NavigationLink(destination: FinalTruncationView(), isActive: $isShowingDetailView) {EmptyView()}
                    .hidden()
                if let errorMessage, !isLoading {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(height: 20)
                }
                Button("Next") {
                    if providerTab == 0 {
                        checkAppleMusicLogin()
                    } else {
                        checkForLogin()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading || (providerTab == 0 ? appleMusicToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : spDcCookie.isEmpty))
            }
            .padding(.vertical, 15)
            
        }
        .padding(.horizontal, 20)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            if providerTab == 0 {
                loginMethod = false
            }
        }
        .onDisappear {
            appleMusicWebState.stopPolling()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("didLogIn"))) { _ in
            loggedIn = true
        }
    }

    func checkAppleMusicLogin() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                let storefront = try await ViewModel.shared.appleMusicLyricProvider.verifyTokenAndFetchStorefront(mediaUserToken: appleMusicToken)
                appleMusicStorefront = storefront
                ViewModel.shared.userDefaultStorage.preferAppleMusicLyrics = true
                ViewModel.shared.userDefaultStorage.hasOnboarded = true
                isShowingDetailView = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
    
    func checkForLogin() {
        isLoading = true
        Task {
            do {
                try await ViewModel.shared.spotifyLyricProvider.generateAccessToken()
                isShowingDetailView = true
                errorMessage = nil
                ViewModel.shared.userDefaultStorage.hasOnboarded = true
            } catch {
                print("Failed to generate access token: \(error)")
                errorMessage = String(localized: "WRONG SP DC COOKIE TRY AGAIN ⚠️")
            }
            isLoading = false
        }
    }
}
