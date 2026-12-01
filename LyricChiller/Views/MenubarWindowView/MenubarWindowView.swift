//
//  MenubarWindowView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//

import SwiftUI
import Translation

struct MenubarWindowView: View {
    @Environment(\.openURL) var openURL
    @Environment(\.openWindow) var openWindow
    @Environment(ViewModel.self) var viewmodel
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @State var currentHoveredItem = MenubarButtonHighlight.none
    @State var supportedLanguages: [Locale.Language] = []

    private var hasCurrentTrack: Bool {
        guard viewmodel.isPlayerRunning,
              let name = viewmodel.currentlyPlayingName?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !name.isEmpty
    }

    private var sliderTint: Color {
        viewmodel.currentBackground == nil ? .accentColor : .white
    }

    private var playbackProgressColor: Color {
        viewmodel.currentBackground == nil ? .primary : .white
    }

    private func formattedPlaybackTime(_ milliseconds: TimeInterval?) -> String {
        guard let milliseconds, milliseconds.isFinite, milliseconds >= 0 else {
            return "--:--"
        }

        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = [.pad]
        return formatter.string(from: TimeInterval(Int(milliseconds / 1000))) ?? "0:00"
    }

    private func synchronizeVolume() {
        guard viewmodel.isPlayerRunning,
              let volume = viewmodel.currentPlayerInstance.volume else { return }
        viewmodel.currentVolume = min(max(volume, 0), 100)
    }
    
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
                RoundedRectangle(cornerRadius: 9)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 38, weight: .regular))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 112, height: 112)
            }
            
            ZStack {
                if hasCurrentTrack, viewmodel.isFetching {
                    Rectangle()
                        .fill(Color.black.opacity(0.5))
                        .clipShape(.rect(cornerRadius: 9))
                    
                    ProgressView()
                }
            }
            .animation(.smooth(duration: 2), value: viewmodel.isFetching)
        }
        .frame(width: 112, height: 112)
    }
    
    @ViewBuilder
    var songDetails: some View {
        Group {
            if hasCurrentTrack {
                VStack {
                    MarqueeText(viewmodel.currentlyPlayingName ?? "", startDelay: 1.5, alignment: .leading, leftFade: 2)
                        .frame(height: 15)
                    MarqueeText(viewmodel.currentlyPlayingArtist ?? "Unknown Artist", startDelay: 1.5, alignment: .leading, leftFade: 2)
                        .font(.caption)
                        .frame(height: 15)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No music playing")
                        .font(.headline)
                    Text("Start playback in your selected music app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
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
                viewmodel.currentPlayerInstance.togglePlayback()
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
        .disabled(!viewmodel.isPlayerRunning)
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
                }
                songControls
                
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let currentTime = hasCurrentTrack ? viewmodel.currentPlayerInstance.currentTime : nil
                    let duration = max(Double(viewmodel.duration), 1)

                    ProgressView(
                        value: min(max(currentTime ?? 0, 0), duration),
                        total: duration
                    )
                        .progressViewStyle(ColoredThinProgressViewStyle(color: playbackProgressColor, thickness: 4))
                        .frame(height: 4)
                        .padding(.horizontal, 4)

                    HStack {
                        Text(hasCurrentTrack ? formattedPlaybackTime(currentTime) : "--:--")
                            .font(.caption2)
                        Spacer()
                        Text(hasCurrentTrack ? viewmodel.formattedDuration : "--:--")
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
        if viewmodel.showLyrics {
            return .enabled
        } else {
            return .clickable
        }
    }

    private var lyricsControlHighlight: MenubarButtonHighlight {
        switch displayLyrics {
        case .enabled:
            .hideMenuBarLyrics
        case .disabled:
            .menuBarLyricsUnavailable
        case .clickable:
            .showMenuBarLyrics
        default:
            .none
        }
    }

    private var karaokeControlHighlight: MenubarButtonHighlight {
        switch karaokeWindowButtonState {
        case .enabled:
            .hideKaraokeWindow
        case .disabled:
            .karaokeWindowUnavailable
        case .clickable:
            .showKaraokeWindow
        default:
            .none
        }
    }

    private var karaokeWindowButtonState: ButtonState {
        viewmodel.isKaraokeWindowPresented ? .enabled : .clickable
    }

    private var refreshControlHighlight: MenubarButtonHighlight {
        switch refreshState {
        case .loading:
            .refreshingLyrics
        case .disabled:
            .none
        case .clickable:
            .refreshLyrics
        default:
            .none
        }
    }

    private var translationControlHighlight: MenubarButtonHighlight {
        switch translationState {
        case .enabled:
            .translateEnabled
        case .disabled:
            .translationUnavailable
        case .loading:
            .translationLoading
        case .clickable:
            .translate
        case .missing:
            .translationFail
        }
    }

    private var lyricFileControlHighlight: MenubarButtonHighlight {
        guard deleteOrUploadState != .disabled else { return .none }
        return viewmodel.lyricsIsEmptyPostLoad ? .upload : .delete
    }

    private var currentHoveredDescription: LocalizedStringKey {
        switch currentHoveredItem {
        case .showMenuBarLyrics, .hideMenuBarLyrics:
            lyricsControlHighlight.description
        case .showKaraokeWindow, .hideKaraokeWindow:
            karaokeControlHighlight.description
        case .play, .pause:
            (viewmodel.isPlaying ? MenubarButtonHighlight.pause : .play).description
        case .refreshLyrics, .refreshingLyrics:
            refreshControlHighlight.description
        case .translate, .translateEnabled, .translationFail, .translationLoading, .translationUnavailable:
            translationControlHighlight.description
        case .upload, .delete:
            lyricFileControlHighlight.description
        default:
            currentHoveredItem.description
        }
    }
    
    
    @ViewBuilder
    var lyricModifierView: some View {
        HStack {
            MenubarButton(buttonText: "", imageText: "music.note.list", buttonState: displayLyrics) {
                viewmodel.showLyrics.toggle()
            }
            .accessibilityLabel(lyricsControlHighlight.description)
            .help(lyricsControlHighlight.description)
            .onHover { isHovering in
                currentHoveredItem = isHovering ? lyricsControlHighlight : .none
            }
            MenubarButton(buttonText: "", imageText: "arrow.up.left.and.arrow.down.right", buttonState: displayFullscreen) {
                viewmodel.displayFullscreen.toggle()
                dismiss()
            }
            .onHover { isHovering in
                currentHoveredItem = isHovering ? .enableFullscreen : .none
            }
//            .foregroundStyle(.white)
            MenubarButton(buttonText: "", imageText: "dock.rectangle", buttonState: karaokeWindowButtonState) {
                viewmodel.toggleKaraokeWindow()
            }
            .accessibilityLabel(karaokeControlHighlight.description)
            .help(karaokeControlHighlight.description)
            .onHover { isHovering in
                currentHoveredItem = isHovering ? karaokeControlHighlight : .none
            }
        }
    }

    @ViewBuilder
    var translationAndRomanizationView: some View {
        @Bindable var viewmodel = viewmodel
        Section("Translation Options") {
            if viewmodel.userDefaultStorage.translate {
                Text(!viewmodel.translatedLyric.isEmpty ? "Translated Lyrics 😃" : "No Translation ☹️")
                if viewmodel.translatedLyric.isEmpty {
                    Button("Translation Help") {
                        openURL(URL(string: "https://aviwadhwa.com/TranslationHelp")!)
                    }
                }
            }
            
            Toggle("Translate To \(viewmodel.userLocaleLanguageString)", isOn: $viewmodel.userDefaultStorage.translate)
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
            .disabled(viewmodel.currentlyPlaying == nil)
        }
//        .onChange(of: viewmodel.translationSourceLanguage) {
//        }
        Section("Translation Settings for All Songs") {
            Picker("Target Language", selection: $viewmodel.userDefaultStorage.translationTargetLanguage) {
                Text("System (\(viewmodel.systemLocaleString))").tag(nil as Locale.Language?)
                ForEach(supportedLanguages, id: \.maximalIdentifier) { language in
                    Text(Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.maximalIdentifier).tag(language)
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
    
    var displayFullscreen: ButtonState {
        if viewmodel.displayFullscreen {
            return .enabled
        } else {
            return .clickable
        }
    }
    
    var refreshState: ButtonState {
        guard viewmodel.userDefaultStorage.hasOnboarded,
              viewmodel.currentlyPlaying != nil else {
            return .disabled
        }
        if viewmodel.isFetching {
            return .loading
        } else {
            return .clickable
        }
    }
    
    var translationState: ButtonState {
        if viewmodel.userDefaultStorage.translate {
            if viewmodel.isFetchingTranslation {
                return .loading
            } else if viewmodel.translationExists {
                return .enabled
            } else if !hasCurrentTrack {
                return .enabled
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
        return .clickable
    }
    
    var deleteOrUploadState: ButtonState {
        guard viewmodel.userDefaultStorage.hasOnboarded,
              viewmodel.currentlyPlaying != nil,
              viewmodel.currentlyPlayingName != nil else {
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
        HStack {
            SmallMenubarButton(buttonText: "", imageText: "arrow.clockwise", buttonState: refreshState) {
                Task {
                    do {
                        try await viewmodel.refreshLyrics()
                    } catch {
                        print("Couldn't refresh lyrics: error \(String(describing: error))")
                    }
                }
            }
            .disabled(refreshState == .loading)
            .onHover { isHovering in
                currentHoveredItem = isHovering ? refreshControlHighlight : .none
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
            .disabled(translationState == .disabled)
            .buttonStyle(SmallMenubarButtonStyle(imageText: "translate", buttonState: translationState))
            .onHover { isHovering in
                currentHoveredItem = isHovering ? translationControlHighlight : .none
            }
            SmallMenubarButton(buttonText: "", imageText: viewmodel.lyricsIsEmptyPostLoad ? "arrow.up.document" : "trash", buttonState: deleteOrUploadState) {
                if viewmodel.lyricsIsEmptyPostLoad {
                    Task {
                        do {
                            try await viewmodel.uploadLocalLRCFile()
                        } catch {
                            print("MenuBarWindowView: Upload LRC: Error occurred: \(error)")
                        }
                    }
                } else {
                    guard let currentlyPlaying = viewmodel.currentlyPlaying else { return }
                    viewmodel.deleteLyric(trackID: currentlyPlaying)
                }
            }
            .disabled(viewmodel.isFetching)
            .onHover { isHovering in
                currentHoveredItem = isHovering ? lyricFileControlHighlight : .none
            }
            .contentTransition(.symbolEffect(.replace))
        }
    }
    
    @ViewBuilder
    var systemControlView: some View {
        HStack {
            Button {
                dismiss()
                LyricChillerSettingsWindowController.shared.open(viewModel: viewmodel)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
            }
            .frame(width: 30)
            .keyboardShortcut("s")
            .help("Settings")
            .accessibilityLabel("Settings")
            .onHover { isHovering in
                currentHoveredItem = isHovering ? .settings : .none
            }
            if viewmodel.airplayDelay {
                Image(systemName: "airplayaudio")
                    .opacity(0.8)
            }
            if viewmodel.spotifyConnectDelay {
                Image(systemName: "tortoise")
                    .opacity(0.8)
            }
            Spacer()
            Text(currentHoveredDescription)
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
    
    var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(viewmodel.currentVolume ?? 50) },
            set: { newValue in
                guard viewmodel.isPlayerRunning else { return }
                viewmodel.currentPlayerInstance.setVolume(to: newValue)
                viewmodel.currentVolume = Int(newValue)
            }
        )
    }
    
    @ViewBuilder
    var volumeSlider: some View {
        @Bindable var viewmodel = viewmodel
        HStack(alignment: .center, spacing: 8) {
            Group {
                if let currentVolume = viewmodel.currentVolume {
                    Image(systemName: "speaker.wave.3", variableValue: Double(currentVolume) / 100)
                } else {
                    Image(systemName: "speaker.wave.2")
                }
            }
            .frame(width: 30, height: 28, alignment: .center)
            if #available(macOS 26.0, *) {
                Slider(value: volumeBinding, in: 0...100) {
                    Text("Volume")
                } ticks: {
                    
                }
                .labelsHidden()
                .frame(width: 160)
                .frame(height: 28, alignment: .center)
                .offset(y: 2)
            } else {
                Slider(value: volumeBinding, in: 0...100) {
                    Text("Volume")
                }
                .labelsHidden()
                .frame(width: 160)
                .frame(height: 28, alignment: .center)
                .offset(y: 2)
            }
            ModularSettingsAnimatedValue(text: viewmodel.currentVolume.map(String.init) ?? "—")
                .frame(minWidth: 50, alignment: .trailing)
                .frame(height: 28, alignment: .center)
        }
        .frame(height: 28, alignment: .center)
        .tint(sliderTint)
        .disabled(!viewmodel.isPlayerRunning)
    }
    
    var body: some View {
        VStack {
            headerView
            Divider()
            lyricModifierView
            Divider()
            viewSelector
            if viewmodel.currentPlayer != .other {
                Divider()
                volumeSlider
            }
            Divider()
            systemControlView
        }
        .foregroundStyle(viewmodel.currentBackground == nil ? Color.primary : Color.white)
        .padding(14)
        .background(
            viewmodel.currentBackground
                .brightness(colorScheme == .dark ? -0.4 : -0.8)
                .opacity(0.6)
                .animation(.smooth, value: viewmodel.currentBackground)
        )
        .modifier(MenubarGlassSurfaceModifier())
        .onAppear {
            synchronizeVolume()
        }
        .onChange(of: viewmodel.currentPlayer) { _, _ in
            viewmodel.currentVolume = nil
            synchronizeVolume()
        }
        .onChange(of: viewmodel.isPlayerRunning) { _, isRunning in
            if isRunning {
                synchronizeVolume()
            } else {
                viewmodel.currentVolume = nil
            }
        }
        .onChange(of: viewmodel.isPlaying) { _, isPlaying in
            if isPlaying { synchronizeVolume() }
        }
        .onChange(of: viewmodel.isStopped) { _, isStopped in
            if !isStopped { synchronizeVolume() }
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

private struct MenubarGlassSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .containerBackground(.clear, for: .window)
                .glassEffect(in: .rect(cornerRadius: 16))
        } else {
            content
        }
    }
}

