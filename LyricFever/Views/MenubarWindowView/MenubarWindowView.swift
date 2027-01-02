//
//  MenubarWindowView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//

import SwiftUI
import LaunchAtLogin
import Translation

struct MenubarWindowView: View {
    @Environment(\.openURL) var openURL
    @Environment(\.openWindow) var openWindow
    @Environment(ViewModel.self) var viewmodel
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @State var currentHoveredItem = MenubarButtonHighlight.none
    @State var supportedLanguages: [Locale.Language] = []
    @State var showingNetworkErrorDetails = false
    
    @ViewBuilder
    var profilePicViewHeaderView: some View {
        ZStack {
            if let artworkImage = viewmodel.artworkImage {
                Image(nsImage: artworkImage)
                    .resizable()
                    .frame(width: 112, height: 112)
                    .clipShape(.rect(cornerRadius: 9))
//                    .animation(.smooth(duration: 0.3), value: viewmodel.newAlbum)
                    .apply {
                        if let shareURL = viewmodel.currentPlayerInstance.shareURL(for: viewmodel.currentlyPlaying) {
                            $0
                                .draggable(shareURL)
                        } else {
                            $0
                        }
                    }
                    .shadow(color: viewmodel.currentBackground ?? .clear, radius: 70)
                    .shadow(color: viewmodel.currentBackground ?? .clear, radius: 70)
            } else {
                Image(systemName: "music.note.list")
                    .resizable()
                    .shadow(radius: 1)
                    .scaleEffect(0.5)
                    .background(.gray)
                    .frame(width: 112, height: 112)
                    .clipShape(.rect(cornerRadius: 9))
            }
            
            ZStack {
                if viewmodel.isFetching {
                    Rectangle()
                        .fill(Color.black.opacity(0.5))
                        .clipShape(.rect(cornerRadius: 9))
                    
                    ProgressView()
                        .environment(\.colorScheme, .dark)
                }
            }
            .animation(.smooth(duration: 2), value: viewmodel.isFetching)
        }
        .frame(width: 112, height: 112)
    }
    
    @ViewBuilder
    var songDetails: some View {
        VStack {
            HStack {
                MarqueeText(viewmodel.currentlyPlayingName ?? "-", startDelay: 1.5, alignment: .leading, leftFade: 2)
                .frame(height: 15)
            }
            HStack {
                MarqueeText(viewmodel.currentlyPlayingArtist ?? "-", startDelay: 1.5, alignment: .leading, leftFade: 2)
                    .font(.caption)
                    .frame(height: 15)
            }
        }
    }

    // Overflow menu beside the song title/artist for per-song actions
    @ViewBuilder
    var songOptionsMenu: some View {
        let revision = viewmodel.trackRevision
        Menu {
            Toggle("Mark Song as Instrumental", isOn: Binding(
                get: { viewmodel.isCurrentSongInstrumental },
                set: { if revision == viewmodel.trackRevision { viewmodel.setCurrentSongInstrumental($0) } }
            ))
            .disabled(viewmodel.currentlyPlaying == nil)
            Toggle("Mark Album as Instrumental", isOn: Binding(
                get: { viewmodel.isCurrentAlbumInstrumental },
                set: { if revision == viewmodel.trackRevision { viewmodel.setCurrentAlbumInstrumental($0) } }
            ))
            .disabled(viewmodel.currentAlbumInstrumentalKey == nil)
        } label: {
            Image(systemName: "ellipsis")
        }
        .environment(\.colorScheme, .dark)
        .menuIndicator(.hidden)
        .tint(viewmodel.currentBackground ?? .accentColor)
        .frame(width: 30)
        .disabled(!viewmodel.canEditTrack)
        .help("Song options")
    }

    // Toggles the network error details panel (see networkErrorDetailsPanel) open/closed.
    // Styled the same way as the play/pause button (accessoryBar style, dark color scheme) so
    // it reads as a subdued, transparent menu-bar-style control rather than a loud warning.
    @ViewBuilder
    var networkErrorToggleButton: some View {
        if !viewmodel.networkFetchErrors.isEmpty || showingNetworkErrorDetails {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    showingNetworkErrorDetails.toggle()
                }
            } label: {
                Image(systemName: showingNetworkErrorDetails ? "chevron.left" : "exclamationmark.triangle.fill")
                    .frame(width: 20)
            }
            .environment(\.colorScheme, .dark)
            .buttonStyle(.accessoryBar)
            .help(showingNetworkErrorDetails ? "Hide lyric fetch errors" : "Lyric fetch error — click for details")
        }
    }

    @ViewBuilder
    var networkErrorDetailsPanel: some View {
        // Sized by the caller (matched to systemControlView's footprint, not a guessed height
        // here) — this just needs to scroll within whatever space it's given.
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(viewmodel.networkFetchErrors.enumerated()), id: \.offset) { _, error in
                    Text(error)
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 12)
        }
        .environment(\.colorScheme, .dark)
    }
    
    @ViewBuilder
    var songControls: some View {
        HStack {
            SongControlButton(systemImage: "backward.fill") {
                viewmodel.currentPlayerInstance.rewind()
            }
            .onHover { isHovering in
                currentHoveredItem = isHovering ? .rewind : .none
            }
            SongControlButton(systemImage: viewmodel.isPlaying ? "pause.fill" : "play.fill", wiggle: false) {
                viewmodel.togglePlayback()
            }
//            .controlSize(.large)
            .onHover { isHovering in
                currentHoveredItem = isHovering ? (viewmodel.isPlaying ? .pause : .play) : .none
            }
            .keyboardShortcut(" ", modifiers: [])
            .contentTransition(.symbolEffect(.replace, options: .speed(2)))
            
            SongControlButton(systemImage: "forward.fill") {
                viewmodel.currentPlayerInstance.forward()
            }
            .onHover { isHovering in
                currentHoveredItem = isHovering ? .forward : .none
            }
        }
        .frame(height: 30)
//        .buttonStyle(.accessoryBar)
    }
    
    @ViewBuilder
    var headerView: some View {
        HStack(spacing: 12) {
            profilePicViewHeaderView
                .onHover { isHovering in
                    currentHoveredItem = isHovering ? viewmodel.currentPlayerInstance.currentHoverItem : .none
                }
                .onTapGesture {
                    viewmodel.currentPlayerInstance.activate()
                    dismiss()
                }
            VStack {
                HStack {
                    songDetails
                    Spacer()
                    networkErrorToggleButton
                    songOptionsMenu
//                    LikeButton()
//                        .task(id: viewmodel.currentlyPlaying) {
//                            guard let currentlyPlaying = viewmodel.currentlyPlaying else {
//                                print("Ignoring nil currentlyPlaying for heart check")
//                                return
//                            }
//                            print("Task to check if \(viewmodel.currentlyPlaying) is hearted")
//                            do {
//                                viewmodel.isHearted = try await viewmodel.spotifyLyricProvider.checkHeartedStatusFor(trackID: currentlyPlaying)
//                            } catch {
//                                print(error)
//                            }
//                        }
//                        .onHover { isHovering in
//                            currentHoveredItem = isHovering ? (viewmodel.isHearted ? .unheart : .heart) : .none
//                        }
                }
                songControls

                // Ticks once a second on its own — no app-level Timer needed — so the bar and
                // label advance smoothly between the lyric updater's own (infrequent) checks,
                // which still own the actual synced value: this just extrapolates from it.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let hasTrack = viewmodel.currentlyPlaying != nil && viewmodel.userDefaultStorage.hasOnboarded
                    let liveTime = viewmodel.currentTimeValue(for: context.date)
                    ProgressView(value: hasTrack && viewmodel.duration > 0 ? liveTime : 0, total: Double(max(1, viewmodel.duration)))
                        .progressViewStyle(ColoredThinProgressViewStyle(color: .secondary, thickness: 4))
                        .frame(height: 4)
                        .padding(.horizontal, 4)
                        .environment(\.colorScheme, .dark)

                    HStack {
                        Text(hasTrack ? viewmodel.formattedCurrentTime(for: context.date) : "--:--")
                            .font(.caption2)
                        Spacer()
                        Text(hasTrack && viewmodel.duration > 0 ? viewmodel.formattedDuration : "--:--")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        // even out vertical padding with divider as compared to Menubar button
        .padding(.bottom, 2)
    }
    
    var displayLyrics: ButtonState {
        if !viewmodel.userDefaultStorage.hasOnboarded {
            return .disabled
        } else if viewmodel.lyricsIsEmptyPostLoad {
            return .disabled
        } else if viewmodel.showLyrics {
            return .enabled
        } else {
            return .clickable
        }
    }
    
    
    @ViewBuilder
    var lyricModifierView: some View {
        HStack {
            MenubarButton(buttonText: "", imageText: "music.note.list", buttonState: displayLyrics) {
                viewmodel.showLyrics.toggle()
            }
            .onHover { isHovering in
                if isHovering {
                    switch displayLyrics {
                        case .enabled:
                            currentHoveredItem = .disableLyrics
                        case .disabled:
                            currentHoveredItem = .unavailableLyrics
                        case .clickable:
                            currentHoveredItem = .enableLyrics
                        default:
                            currentHoveredItem = .none
                    }
                } else {
                    currentHoveredItem = .none
                }
            }
            MenubarButton(buttonText: "", imageText: "arrow.up.left.and.arrow.down.right", buttonState: displayFullscreen) {
                viewmodel.displayFullscreen.toggle()
                dismiss()
            }
            .onHover { isHovering in
                currentHoveredItem = isHovering ? .enableFullscreen : .none
            }
//            .foregroundStyle(.white)
            MenubarButton(buttonText: "", imageText: "dock.rectangle", buttonState: displayKaraoke) {
                viewmodel.userDefaultStorage.karaoke.toggle()
            }
            .onHover { isHovering in
                if isHovering {
                    switch displayKaraoke {
                        case .enabled:
                            currentHoveredItem = .disableKaraoke
                        case .disabled:
                            currentHoveredItem = .unavailableKaraoke
                        case .clickable:
                            currentHoveredItem = .enableKaraoke
                        default:
                            currentHoveredItem = .none
                    }
                } else {
                    currentHoveredItem = .none
                }
            }
        }
    }

    @ViewBuilder
    var translationAndRomanizationView: some View {
        TranslationOptionsContent(supportedLanguages: supportedLanguages)
    }
    
    @ViewBuilder
    var spotifyConnectDelayPicker: some View {
        Text("TODO")
    }
    
    
    var displayFullscreen: ButtonState {
        if !viewmodel.userDefaultStorage.hasOnboarded {
            return .disabled
        } else if viewmodel.displayFullscreen {
            return .enabled
        } else {
            return .clickable
        }
    }
    
    var displayKaraoke: ButtonState {
        guard viewmodel.userDefaultStorage.hasOnboarded else {
            return .disabled
        }
        guard viewmodel.showLyrics else {
            return .disabled
        }
        guard !viewmodel.lyricsIsEmptyPostLoad else {
            return .disabled
        }
        if viewmodel.userDefaultStorage.karaoke {
            return .enabled
        } else {
            return .clickable
        }
    }
    
    var refreshState: ButtonState {
        guard viewmodel.canEditTrack else {
            return .disabled
        }
        if viewmodel.isFetching {
            return .loading
        } else {
            return .clickable
        }
    }
    
    var translationState: ButtonState {
        guard viewmodel.userDefaultStorage.hasOnboarded else {
            return .disabled
        }
        guard !viewmodel.lyricsIsEmptyPostLoad else {
            return .disabled
        }
        if viewmodel.userDefaultStorage.translate {
            if viewmodel.isFetchingTranslation {
                return .loading
            } else if viewmodel.translationExists {
                return .enabled
            } else if viewmodel.isFetching {
                // The lyrics are still being searched for, with their translation to follow
                return .loading
            } else {
                return .missing
            }
        } else if viewmodel.userDefaultStorage.romanize {
            return .enabled
        } else {
            return .clickable
        }
    }
    
    var searchState: ButtonState {
        guard viewmodel.canEditTrack else {
            return .disabled
        }
        return .clickable
    }
    
    var deleteOrUploadState: ButtonState {
        guard viewmodel.canEditTrack else {
            return .disabled
        }
        // attach a separate disabled modifier to prevent slash flashing
//        if viewmodel.isFetching {
//            return .disabled
//        }
        return .clickable
    }
    
    @ViewBuilder
    var viewSelector: some View {
        @Bindable var viewmodel = viewmodel
        let target = viewmodel.currentlyPlaying
        HStack {
            SmallMenubarButton(buttonText: "", imageText: "arrow.clockwise", buttonState: refreshState) {
                Task {
                    do {
                        guard viewmodel.currentlyPlaying == target else { return }
                        try await viewmodel.refreshLyrics()
                    } catch {
                        print("Couldn't refresh lyrics: error \(String(describing: error))")
                    }
                }
            }
            .disabled(refreshState == .loading || viewmodel.isCurrentSongInstrumental || viewmodel.isCurrentAlbumInstrumental)
            .onHover { isHovering in
                if isHovering {
                    switch refreshState {
                        case .loading:
                            currentHoveredItem = .refreshingLyrics
                        case .disabled:
                            currentHoveredItem = .none
                        case .clickable:
                            currentHoveredItem = .refreshLyrics
                        default:
                            currentHoveredItem = .none
                    }
                } else {
                    currentHoveredItem = .none
                }
            }
            SmallMenubarButton(buttonText: "", imageText: "magnifyingglass", buttonState: searchState) {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "search")
            }
            .onHover { isHovering in
                if isHovering {
                    currentHoveredItem = .search
                } else {
                    currentHoveredItem = .none
                }
            }
            Menu {
                translationAndRomanizationView
            } label: {

            }
            .tint(viewmodel.currentBackground ?? .accentColor)
            .disabled(translationState == .disabled)
            .buttonStyle(SmallMenubarButtonStyle(imageText: "translate", buttonState: translationState))
            .onHover { isHovering in
                if isHovering {
                    switch translationState {
                        case .enabled:
                            currentHoveredItem = .translateEnabled
                        case .disabled:
                            currentHoveredItem = .translationUnavailable
                        case .loading:
                            currentHoveredItem = .translationLoading
                        case .clickable:
                            currentHoveredItem = .translate
                        case .missing:
                            currentHoveredItem = .translationFail
                    }
                } else {
                    currentHoveredItem = .none
                }
            }
            SmallMenubarButton(buttonText: "", imageText: viewmodel.lyricsIsEmptyPostLoad ? "arrow.up.document" : "trash", buttonState: deleteOrUploadState) {
                if viewmodel.lyricsIsEmptyPostLoad {
                    Task {
                        do {
                            guard viewmodel.currentlyPlaying == target else { return }
                            try await viewmodel.uploadLocalLRCFile()
                        } catch {
                            print("MenuBarWindowView: Upload LRC: Error occurred: \(error)")
                        }
                    }
                } else {
                    guard let target else { return }
                    viewmodel.deleteLyric(trackID: target)
                }
            }
            .disabled(viewmodel.isFetching || viewmodel.isCurrentSongInstrumental || viewmodel.isCurrentAlbumInstrumental)
            .onHover { isHovering in
                if isHovering {
                    if viewmodel.lyricsIsEmptyPostLoad {
                        currentHoveredItem = .upload
                    } else {
                        currentHoveredItem = .delete
                    }
                } else {
                    currentHoveredItem = .none
                }
            }
            .contentTransition(.symbolEffect(.replace))
        }
    }
    
    private func offsetMenu(forSong: Bool) -> some View {
        let revision = viewmodel.trackRevision
        let offset = viewmodel.lyricOffset(forSong: forSong)
        let modifiers: EventModifiers = forSong ? [.command, .option] : [.command, .option, .shift]
        return Menu {
            Button("Show 100 ms earlier") { viewmodel.adjustLyricOffset(by: 100, forSong: forSong, revision: revision) }
                .keyboardShortcut("]", modifiers: modifiers)
                .disabled(offset >= 5000)
            Button("Show 100 ms later") { viewmodel.adjustLyricOffset(by: -100, forSong: forSong, revision: revision) }
                .keyboardShortcut("[", modifiers: modifiers)
                .disabled(offset <= -5000)
            Button("Reset timing") { viewmodel.adjustLyricOffset(by: nil, forSong: forSong, revision: revision) }
                .keyboardShortcut("0", modifiers: modifiers)
                .disabled(offset == 0)
        } label: {
            let scope = forSong ? String(localized: "This song") : String(localized: "All songs")
            Text(verbatim: "\(scope)  \(offset > 0 ? "+" : "")\(offset) ms")
        }
        .disabled(forSong && !viewmodel.canEditTrack)
    }

    @ViewBuilder
    var streamingDelayView: some View {
        @Bindable var viewmodel = viewmodel
        if viewmodel.currentPlayer == .spotify {
            Toggle("Spotify Connect Audio Delay", isOn: $viewmodel.spotifyConnectDelay)
                .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
            if viewmodel.currentPlayer == .spotify && viewmodel.spotifyConnectDelay {
                Text("Offset is \(viewmodel.userDefaultStorage.spotifyConnectDelayCount) ms")
            }
        }
        Toggle("AirPlay Audio Delay", isOn: $viewmodel.airplayDelay)
            .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
        Menu("Lyric timing") {
            offsetMenu(forSong: true)
            offsetMenu(forSong: false)
        }
        .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
        Divider()
    }

    @ViewBuilder
    var otherOptions: some View {
        @Bindable var viewmodel = viewmodel
        Toggle("Show Song Details in Menubar", isOn: $viewmodel.userDefaultStorage.showSongDetailsInMenubar)
        Divider()
        streamingDelayView
        Button("Settings (New Karaoke Settings!)") {
            openWindow(id: "onboarding")
            NSApplication.shared.activate(ignoringOtherApps: true)
            // send notification to check auth
            NotificationCenter.default.post(name: Notification.Name("didClickSettings"), object: nil)
        }.keyboardShortcut("s")
        LaunchAtLogin.Toggle(String(localized: "Launch at Login"))
        .disabled(!viewmodel.userDefaultStorage.hasOnboarded)
        .keyboardShortcut("l")
        Button("Check for Updates…") {
            viewmodel.updaterService.updaterController.checkForUpdates(nil)
        }
        Divider()
            .keyboardShortcut("u")
        Button("Buy Me A Beer (Thank You)!") {
            openURL(URL(string: "https://buymeacoffee.com/aviwadhwalyricfever")!)
        }
    }
    
    @ViewBuilder
    var systemControlView: some View {
        HStack {
            if #available(macOS 26.0, *) {
                Menu {
                    otherOptions
//                        .foregroundStyle(viewmodel.currentBackground ?? .primary)
                } label: {

                        Text("...")
                }
                .tint(viewmodel.currentBackground ?? .accentColor)
                .environment(\.colorScheme, .dark)
                .menuIndicator(.hidden)
                .onHover { isHovering in
                    if isHovering {
                        currentHoveredItem = .moreOptions
                    } else {
                        currentHoveredItem = .none
                    }
                }
            } else {
                Menu {
                    otherOptions
                        .foregroundStyle(viewmodel.currentBackground ?? .primary)
                } label: {

                        Text("...")
                }
                .tint(viewmodel.currentBackground ?? .accentColor)
                .frame(width: 30)
                .environment(\.colorScheme, .dark)
                .menuIndicator(.hidden)
                .onHover { isHovering in
                    if isHovering {
                        currentHoveredItem = .moreOptions
                    } else {
                        currentHoveredItem = .none
                    }
                }
            }
            if viewmodel.airplayDelay {
                Image(systemName: "airplayaudio")
                    .opacity(0.8)
            }
            if viewmodel.currentPlayer == .spotify && viewmodel.spotifyConnectDelay {
                Image(systemName: "tortoise")
                    .opacity(0.8)
            }
            Spacer()
            Text(currentHoveredItem.description)
                .minimumScaleFactor(0.8)
                .textCase(.uppercase)
                .font(.system(size: 12, weight: .light, design: .monospaced))
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .onHover { isHovering in
                if isHovering {
                    currentHoveredItem = .quit
                } else {
                    currentHoveredItem = .none
                }
            }
        }
        .padding(.top, 8)
    }
    
    var menubarSizeSliderBinding: Binding<Double> {
        Binding (
            get: { Double(viewmodel.userDefaultStorage.truncationLength) },
            set: { newValue in
                let steps = MenubarText.lengths
                let closest = steps.min(by: { abs(Double($0) - newValue) < abs(Double($1) - newValue) }) ?? 40
                viewmodel.userDefaultStorage.truncationLength = closest
            }
        )
    }
    
    var spotifyDelayBinding: Binding<Double> {
        Binding(
            get: { Double(viewmodel.userDefaultStorage.spotifyConnectDelayCount) },
            set: { newValue in
                let snapped = (round(newValue / 100) * 100)
                viewmodel.userDefaultStorage.spotifyConnectDelayCount = Int(snapped)
                viewmodel.resyncToPlayerPosition()
            }
        )
    }
    
    @ViewBuilder
    var menubarSizeSlider: some View {
        @Bindable var viewmodel = viewmodel
        HStack {
            Image(systemName: "textformat.size")
                .frame(width: 30)
            Slider(value: menubarSizeSliderBinding, in: 10...60, step: 10, label: {
                Text("Menubar Size")
            })
            .labelsHidden()
            .frame(width: 160)
            Text("\(viewmodel.userDefaultStorage.truncationLength)")
                .frame(width: 23)
        }
        .tint(.secondary)
    }

    @ViewBuilder
    var spotifyDelaySlider: some View {
        @Bindable var viewmodel = viewmodel
        HStack {
            Image(systemName: "tortoise")
                .frame(width: 34, alignment: .trailing)
            Slider(value: spotifyDelayBinding, in: 300...3000, step: 100) {
                Text("Spotify Delay")
            }
            .labelsHidden()
            .frame(width: 160)
            let seconds = Double(viewmodel.userDefaultStorage.spotifyConnectDelayCount) / 1000.0
            Text("\(seconds.formatted(.number.precision(.fractionLength(1))))s")
                .frame(width: 27)
        }
        .tint(.secondary)
    }
    
    var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(viewmodel.currentVolume) },
            set: { newValue in
                viewmodel.currentPlayerInstance.setVolume(to: newValue)
                viewmodel.currentVolume = Int(newValue)
            }
        )
    }
    
    @ViewBuilder
    var volumeSlider: some View {
        @Bindable var viewmodel = viewmodel
        HStack {
            Image(systemName: "speaker.wave.3", variableValue: Double(viewmodel.currentVolume)/100)
                .frame(width: 30)
            if #available(macOS 26.0, *) {
                Slider(value: volumeBinding, in: 0...100) {
                    Text("Volume")
                } ticks: {
                    
                }
                .labelsHidden()
                .frame(width: 160)
            } else {
                Slider(value: volumeBinding, in: 0...100) {
                    Text("Volume")
                }
                .labelsHidden()
                .frame(width: 160)
            }
            Text("\(viewmodel.currentVolume)")
                .frame(width: 23)
        }
        .tint(.secondary)
    }
    
    var body: some View {
        VStack {
            headerView
            Divider()
            lyricModifierView
            Divider()
            viewSelector
            Divider()
            menubarSizeSlider
                .environment(\.colorScheme, .dark)
            volumeSlider
                .environment(\.colorScheme, .dark)
            if viewmodel.currentPlayer == .spotify && viewmodel.spotifyConnectDelay {
                Divider()
                spotifyDelaySlider
                    .environment(\.colorScheme, .dark)
            }
            Divider()
            // systemControlView is always laid out (invisible when the error panel is shown)
            // purely so the ZStack below takes on its exact size — the panel then stretches to
            // fill that same footprint instead of using an independently-guessed height.
            ZStack {
                systemControlView
                    .opacity(0)
                    .allowsHitTesting(false)
                if showingNetworkErrorDetails {
                    networkErrorDetailsPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    systemControlView
                }
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(
            viewmodel.currentBackground
                .brightness(colorScheme == .dark ? -0.4 : -0.5)
                .opacity(0.8)
                .animation(.smooth, value: viewmodel.currentBackground)
        )
        .animation(.snappy(duration: 0.25), value: showingNetworkErrorDetails)
        .background {
            // Invisible button so Esc closes the window, even with nothing focused
            Button("Close") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onChange(of: viewmodel.networkFetchErrors) {
            if viewmodel.networkFetchErrors.isEmpty {
                showingNetworkErrorDetails = false
            }
        }
        .onChange(of: viewmodel.trackRevision) {
            showingNetworkErrorDetails = false
        }
        .onAppear {
            if !viewmodel.isStopped {
                viewmodel.currentVolume = viewmodel.currentPlayerInstance.volume
            }
        }
        .task {
            let languages = await Task.detached {
                await LanguageAvailability().supportedLanguages
            }.value
            await MainActor.run {
                supportedLanguages = languages
            }
        }
    }
}

