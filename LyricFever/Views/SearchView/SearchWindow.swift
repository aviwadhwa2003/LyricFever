//
//  SearchWindow.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-09-02.
//

import SwiftUI

struct SearchWindow: View {
    @Environment(ViewModel.self) var viewmodel
    @State var trackName: String = ""
    @State var currentProvider: String = ""
    @State var artistName: String = ""
    @State private var searchResults: [SongResult] = []
    @State var isFetching = false
    @State private var searchTarget: String?
    @State private var selectedLyric: UUID? = nil
    @State private var lyricsAreApplied: Bool = false
    @State private var searchTask: Task<Void, Never>? = nil
    
    private let overlayHeight: CGFloat = 250
    
    @ViewBuilder
    var searchControlsView: some View {
        HStack {
            Text("Song Name")
            TextField("", text: $trackName)
                .padding(.trailing, 30)
            Text("Artist Name:")
            TextField("", text: $artistName)
                .padding(.trailing, 30)
            Button {
                searchResults = []
                // cancel any stale search task
                searchTask?.cancel()
                searchTask = Task { @MainActor in
                    do {
                        try await searchLyrics()
                    } catch {
                        print("Search Task Error: \(error)")
                    }
                }
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .disabled(isFetching)
            .keyboardShortcut(.defaultAction)
            .tint(.primary)
        }
    }
    
    @ViewBuilder
    var searchResultsView: some View {
        SearchResultsNSTableView(results: searchResults, selectedID: $selectedLyric)
    }
    
    @ViewBuilder
    var selectedLyricView: some View {
        if let selectedLyric, let selectedLyricLyric = searchResults.first(where: { $0.id == selectedLyric}) {
            HStack {
                LyricPreviewNSTableView(lyrics: selectedLyricLyric.lyrics)
                              .frame(width: 400)
                Spacer()
                Button {
                    guard let searchTarget else { return }
                    lyricsAreApplied = viewmodel.applyManualLyrics(selectedLyricLyric.lyrics, to: searchTarget)
                } label: {
                    Label(lyricsAreApplied ? "Lyrics were applied!" : "Click to Use", systemImage: "checkmark")
                        .bold()
                        .frame(width: 230)
                }
                .buttonStyle(.borderedProminent)
                .disabled(lyricsAreApplied || viewmodel.isCurrentAlbumInstrumental || viewmodel.isCurrentSongInstrumental || searchTarget == nil || searchTarget != viewmodel.currentlyPlaying)
                .tint(lyricsAreApplied ? .gray : .green)
            }
            .padding()
//            .id(selectedLyric)
            .transition(.move(edge: .bottom))
            .frame(maxWidth: .infinity)
            .frame(height: overlayHeight)
            .background(
                .thinMaterial
            )
        }
    }
    
    @ViewBuilder
    var searchWindow: some View {
        VStack {
            searchControlsView
            ZStack {
                searchResultsView
                loadingView
            }
        }
        // Reserve space when the bottom overlay is visible so rows aren’t hidden
        .padding(.bottom, selectedLyric != nil ? overlayHeight : 0)
        .padding()
    }
    
    @ViewBuilder
    var loadingView: some View {
        if isFetching {
            Rectangle()
                .fill(Color.black.opacity(0.5))
                .frame(width: 80, height: 80)
                .cornerRadius(10)
            ProgressView()
        }
    }
    
    func searchLyrics() async throws {
        guard !Task.isCancelled else { return }
        selectedLyric = nil
        searchTarget = viewmodel.currentlyPlaying
        isFetching = true
        defer { isFetching = false }
        searchResults = []
        for lyricProvider in viewmodel.allNetworkLyricProvidersForSearch {
            if lyricProvider is SpotifyLyricProvider && viewmodel.userDefaultStorage.cookie.isEmpty { continue }
            if Task.isCancelled { return }
            currentProvider = lyricProvider.providerName
            // One provider failing (e.g. timing out) must not stop the rest from being searched.
            do {
                let results = try await lyricProvider.search(trackName: trackName, artistName: artistName)
                if Task.isCancelled { return }
                searchResults.append(contentsOf: results.filter {
                    !NetworkFetchReturn(lyrics: $0.lyrics).cleaned().lyrics.isEmpty
                })
            } catch {
                print("Search: \(lyricProvider.providerName) failed, continuing with the next provider: \(error)")
            }
        }
    }
    
    var body: some View {
        searchWindow
            .onExitCommand {
                selectedLyric = nil
            }
            .overlay(
                VStack {
                    selectedLyricView.ignoresSafeArea()
                }
                    .animation(.snappy(duration: 0.2), value: selectedLyric)
                , alignment: .bottom)
            .onAppear {
                trackName = viewmodel.currentlyPlayingName ?? ""
                artistName = viewmodel.currentlyPlayingArtist ?? ""
                // start initial search, canceling any potential concurrent search task
                searchTask?.cancel()
                searchTask = Task { @MainActor in
                    do {
                        try await searchLyrics()
                    } catch {
                        print("Search task error: \(error)")
                    }
                }
            }
            .onChange(of: selectedLyric) {
                lyricsAreApplied = false
            }
            .onChange(of: viewmodel.trackRevision) {
                searchTarget = nil
                selectedLyric = nil
                // cancel stale search tasks
                searchTask?.cancel()
                isFetching = false
                searchResults = []
                lyricsAreApplied = false
            }
            .onChange(of: viewmodel.currentlyPlayingName) { oldName, newName in
                if let newName {
                    trackName = newName
                }
            }
            .onChange(of: viewmodel.currentlyPlayingArtist) { oldArtist, newArtist in
                if let newArtist {
                    artistName = newArtist
                }
            }
            .tint(viewmodel.currentBackground)
        .navigationTitle("Searching for \(viewmodel.currentlyPlayingName ?? "-") by \(viewmodel.currentlyPlayingArtist ?? "-")")
        .presentedWindowToolbarStyle(.unified)
    }
}
