//
//  SearchWindow.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-09-02.
//

import SwiftUI

/// What a Search window shows: the fields, the results and the selection. It is a class so it can
/// outlive the view: the fullscreen toolbar's popover is rebuilt every time it opens, and holds one of
/// these so closing and reopening it doesn't throw the results away. The search runs against this
/// object, not the view, so one that is still running when the popover closes carries on.
@Observable @MainActor
final class SearchSession {
    var trackName = ""
    var artistName = ""
    var albumName = ""
    var currentProvider = ""
    /// What the results were searched with, which the fields may since have been edited away from.
    var query = SearchRanking.Query()
    var searchResults: [SongResult] = []
    var isFetching = false
    var selectedLyric: UUID? = nil
    var lyricsAreApplied = false
    var searchTask: Task<Void, Never>? = nil
    /// Whether a search has been started for `searchedTrackID`.
    var hasSearched = false
    /// The song the results belong to.
    var searchedTrackID: String? = nil
}

struct SearchWindow: View {
    @Environment(ViewModel.self) var viewmodel
    /// Shown in a popover (the fullscreen toolbar) instead of its own window. The layout was drawn for
    /// an opaque window background, so a popover gives it one, and keeps the preview bar inside the
    /// popover instead of running it out to the (rounded, inset) popover edges.
    var isPopover = false
    /// Passed by the popover so its results survive it closing. The standalone window doesn't pass
    /// one and starts fresh each time it opens, as before.
    var sharedSession: SearchSession? = nil
    @State private var ownSession = SearchSession()
    private var session: SearchSession { sharedSession ?? ownSession }
    @AppStorage("prioritizeWordSync") private var prioritizeWordSync = true

    private var trackName: String { get { session.trackName } nonmutating set { session.trackName = newValue } }
    private var artistName: String { get { session.artistName } nonmutating set { session.artistName = newValue } }
    private var albumName: String { get { session.albumName } nonmutating set { session.albumName = newValue } }
    private var currentProvider: String { get { session.currentProvider } nonmutating set { session.currentProvider = newValue } }
    private var searchResults: [SongResult] { get { session.searchResults } nonmutating set { session.searchResults = newValue } }
    private var isFetching: Bool { get { session.isFetching } nonmutating set { session.isFetching = newValue } }
    private var selectedLyric: UUID? { get { session.selectedLyric } nonmutating set { session.selectedLyric = newValue } }
    private var lyricsAreApplied: Bool { get { session.lyricsAreApplied } nonmutating set { session.lyricsAreApplied = newValue } }
    private var searchTask: Task<Void, Never>? { get { session.searchTask } nonmutating set { session.searchTask = newValue } }
    
    private let overlayHeight: CGFloat = 250
    
    @ViewBuilder
    var searchControlsView: some View {
        HStack {
            Text("Song Name:")
            TextField("", text: Bindable(session).trackName)
                .padding(.trailing, 12)
            Text("Artist Name:")
            TextField("", text: Bindable(session).artistName)
                .padding(.trailing, 12)
            Text("Album Name:")
            TextField("", text: Bindable(session).albumName)
                .padding(.trailing, 12)
            Button {
                startSearch()
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .disabled(isFetching)
            .tint(.primary)
        }
        .onSubmit {
            if !isFetching { startSearch() }
        }
    }
    
    var rankedResults: [SongResult] {
        SearchRanking.sorted(searchResults, for: session.query, prioritizeWordSync: prioritizeWordSync)
    }

    var wordSyncToggle: some View {
        Toggle("Prioritize word sync", isOn: $prioritizeWordSync)
            .toggleStyle(.checkbox)
    }

    @ViewBuilder
    var searchResultsView: some View {
        SearchResultsNSTableView(results: rankedResults, selectedID: Bindable(session).selectedLyric, onUse: useSelectedLyric, onEscape: escape)
    }
    
    @ViewBuilder
    var selectedLyricView: some View {
        if let selectedLyric, let selectedLyricLyric = searchResults.first(where: { $0.id == selectedLyric}) {
            HStack {
                LyricPreviewNSTableView(lyrics: selectedLyricLyric.lyrics, onEscape: escape, onReturn: useSelectedLyric)
                              .frame(width: 400)
                VStack {
                    Button {
                        use(selectedLyricLyric)
                    } label: {
                        // The trailing symbol says what Return does, then that it has been done.
                        Text(lyricsAreApplied ? "Lyrics were applied!" : "Use Lyrics")
                            .frame(width: 230)
                            .overlay(alignment: .trailing) {
                                Image(systemName: lyricsAreApplied ? "checkmark" : "return")
                            }
                            .bold()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(lyricsAreApplied)
                    .tint(lyricsAreApplied ? .gray : .green)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) { wordSyncToggle }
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
    
    /// Applies a result to the playing song and saves it: the button, Return and double-click.
    private func use(_ result: SongResult) {
        guard !lyricsAreApplied else { return }
        // The song being played, not whatever was typed into the search field.
        let songName = viewmodel.currentlyPlayingName ?? trackName
        let cleanLyrics = NetworkFetchReturn(lyrics: result.lyrics).processed(withSongName: songName, duration: viewmodel.duration).lyrics
        
        if let currentIndex = viewmodel.currentlyPlayingLyricsIndex, currentIndex >= cleanLyrics.count {
            // set currentindex to nil to prevent out of bounds index access with existing UI
            viewmodel.currentlyPlayingLyricsIndex = nil
        }
        
        viewmodel.cancelLyricFetch()
        viewmodel.setNewLyricsColorTranslationRomanizationAndStartUpdater(with: cleanLyrics)
        guard let spotifyID = viewmodel.currentlyPlaying else {
            return
        }
        // thats how i save to coredata
        let _ = SongObject(from: cleanLyrics, with: viewmodel.coreDataContainer.viewContext, trackID: spotifyID, trackName: songName)
        viewmodel.saveCoreData()
        lyricsAreApplied = true
    }

    private func useSelectedLyric() {
        if let result = searchResults.first(where: { $0.id == selectedLyric }) {
            use(result)
        }
    }

    /// Escape closes the lyric preview first; with none open, it closes the fullscreen popover.
    private func escape() {
        if selectedLyric != nil {
            selectedLyric = nil
        } else if isPopover {
            viewmodel.showFullscreenSearch = false
        }
    }

    private func startSearch() {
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
    }

    // Helper to format milliseconds as mm:ss
    private func formattedTimestamp(ms: TimeInterval) -> String {
        let totalSeconds = Int(ms) / 1000
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = [.pad]
        return formatter.string(from: TimeInterval(totalSeconds)) ?? "00:00"
    }
    
    @ViewBuilder
    var searchWindow: some View {
        VStack {
            searchControlsView
                .padding([.horizontal, .top])
            // The results run edge to edge; only the fields above them have a margin.
            ZStack {
                searchResultsView
                loadingView
            }
            // With a result selected, the toggle moves into the preview bar, under the button.
            if selectedLyric == nil {
                HStack {
                    Spacer()
                    wordSyncToggle
                }
                .padding([.horizontal, .bottom], 12)
            }
        }
        // Reserve space when the bottom overlay is visible so rows aren’t hidden
        .padding(.bottom, selectedLyric != nil ? overlayHeight : 0)
    }
    
    @ViewBuilder
    var loadingView: some View {
        if isFetching {
            VStack(spacing: 8) {
                ProgressView()
                Text("Searching \(currentProvider)…")
                    .foregroundStyle(.white)
            }
            .padding()
            .frame(minWidth: 80, minHeight: 80)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 10))
        }
    }
    
    func searchLyrics() async throws {
        selectedLyric = nil
        isFetching = true
        // A cancelled search must not hide the spinner of the one that replaced it.
        defer { if !Task.isCancelled { isFetching = false } }
        searchResults = []
        session.query = SearchRanking.Query(trackName: trackName, artistName: artistName, albumName: albumName, durationMS: viewmodel.duration)
        session.hasSearched = true
        session.searchedTrackID = viewmodel.currentlyPlaying
        for lyricProvider in viewmodel.allNetworkLyricProvidersForSearch {
            if Task.isCancelled { return }
            currentProvider = lyricProvider.providerName
            // One provider failing (e.g. timing out) must not stop the rest from being searched.
            do {
                let results = try await lyricProvider.search(trackName: trackName, artistName: artistName, albumName: albumName)
                if Task.isCancelled { return }
                searchResults.append(contentsOf: results)
            } catch {
                print("Search: \(lyricProvider.providerName) failed, continuing with the next provider: \(error)")
            }
        }
    }
    
    var body: some View {
        searchWindow
            .onExitCommand {
                escape()
            }
            .background {
                // A popover is translucent and tints with whatever is behind it (here the coloured
                // artwork backdrop); the black lyric preview and the opaque results table would sit on
                // that as mismatched slabs. Give the content the same solid background a window has.
                if isPopover {
                    Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
                }
            }
            .overlay(
                VStack {
                    if isPopover {
                        selectedLyricView
                    } else {
                        selectedLyricView.ignoresSafeArea()
                    }
                }
                    .animation(.snappy(duration: 0.2), value: selectedLyric)
                , alignment: .bottom)
            .onAppear {
                // Reopened for the same song (the popover keeps its session): keep the fields, the
                // results and the selection instead of searching again.
                if session.hasSearched, session.searchedTrackID == viewmodel.currentlyPlaying { return }
                lyricsAreApplied = false
                trackName = viewmodel.currentlyPlayingName ?? ""
                artistName = viewmodel.currentlyPlayingArtist ?? ""
                albumName = viewmodel.currentAlbumName ?? ""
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
            .onChange(of: viewmodel.currentlyPlaying) {
                if viewmodel.currentlyPlaying == nil {
                    return
                }
                // cancel stale search tasks
                searchTask?.cancel()
                isFetching = false
                searchResults = []
                // Otherwise the table keeps the preview bar's space reserved with no bar in it.
                selectedLyric = nil
                lyricsAreApplied = false
                session.hasSearched = false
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
            .onChange(of: viewmodel.currentAlbumName) { oldAlbum, newAlbum in
                if let newAlbum {
                    albumName = newAlbum
                }
            }
            .tint(viewmodel.currentBackground)
        .navigationTitle("Searching for \(viewmodel.currentlyPlayingName ?? "-") by \(viewmodel.currentlyPlayingArtist ?? "-")")
        .presentedWindowToolbarStyle(.unified)
    }
}
