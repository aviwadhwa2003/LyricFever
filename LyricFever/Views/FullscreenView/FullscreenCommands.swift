//
//  FullscreenCommands.swift
//  Lyric Fever
//

import SwiftUI

/// What the fullscreen window offers the menu bar. The window publishes it while it has focus, so the
/// menu items act on it then and are off otherwise: the plain arrow keys, in particular, must not be
/// taken from a text field in another window.
struct FullscreenControls {
    var showLyrics: Bool
    var canSearch: Bool
    var canAdjustVolume: Bool
    var toggleLyrics: () -> Void
    var search: () -> Void
    var adjustVolume: (Int) -> Void
}

struct FullscreenControlsKey: FocusedValueKey {
    typealias Value = FullscreenControls
}

extension FocusedValues {
    var fullscreenControls: FullscreenControls? {
        get { self[FullscreenControlsKey.self] }
        set { self[FullscreenControlsKey.self] = newValue }
    }
}

struct FullscreenCommands: Commands {
    @FocusedValue(\.fullscreenControls) private var controls

    var body: some Commands {
        // ⌘H belongs to the lyrics, so the standard Hide item gives it up (it stays, without a shortcut).
        CommandGroup(replacing: .appVisibility) {
            Button("Hide Lyric Fever") { NSApp.hide(nil) }
        }
        CommandMenu("Controls") {
            Button((controls?.showLyrics ?? true) ? "Hide Lyrics" : "Show Lyrics") { controls?.toggleLyrics() }
                .keyboardShortcut("h")
                .disabled(controls == nil)
            Button("Search for Lyrics…") { controls?.search() }
                .keyboardShortcut("f")
                .disabled(controls?.canSearch != true)
            Divider()
            Button("Volume Up") { controls?.adjustVolume(5) }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(controls?.canAdjustVolume != true)
            Button("Volume Down") { controls?.adjustVolume(-5) }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(controls?.canAdjustVolume != true)
        }
    }
}
