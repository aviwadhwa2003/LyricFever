//
//  NarrowPlayerLayout.swift
//  Lyric Fever
//

import SwiftUI

/// The portrait layout the fullscreen window uses when it is narrow, modelled on Apple Music's phone
/// player: a compact header (small cover, title, artist) on top, the lyrics filling the middle, and
/// the progress bar and transport controls at the bottom. The window's toolbar stays where it is.
///
/// Only the arrangement lives here; the pieces are passed in, so the same container can be shown
/// without a player behind it.
struct NarrowPlayerLayout<Header: View, Lyrics: View, Controls: View>: View {
    /// Window width below which the fullscreen window switches to this layout.
    static var switchWidth: CGFloat { 800 }
    /// The edge of the header's cover.
    static var coverSide: CGFloat { 72 }
    /// The cover's corner radius as drawn, after it has been scaled down to `coverSide`.
    static var coverCornerRadius: CGFloat { 6 }
    /// How far the lyrics pane reaches up behind the header. The line that has just been sung slides up
    /// and fades out when the next one becomes current; with the pane starting right under the header it
    /// was cut off at the pane's edge. It leaves through this strip (which fades out towards the top).
    static var lyricsExitRoom: CGFloat { 90 }
    /// How far below the header the active line sits.
    static var lyricsGap: CGFloat { 22 }
    /// The least gap above the header.
    static var minimumHeaderTopPadding: CGFloat { 10 }
    /// The side margin of the header and the controls.
    static var margin: CGFloat { 26 }

    let headerTopPadding: CGFloat
    let header: Header
    let lyrics: Lyrics
    let controls: Controls

    /// `headerTopPadding` is the gap above the header; it is never below the layout's own minimum.
    init(headerTopPadding: CGFloat = 0, @ViewBuilder header: () -> Header, @ViewBuilder lyrics: () -> Lyrics, @ViewBuilder controls: () -> Controls) {
        self.headerTopPadding = max(Self.minimumHeaderTopPadding, headerTopPadding)
        self.header = header()
        self.lyrics = lyrics()
        self.controls = controls()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Self.margin)
                .padding(.top, headerTopPadding)
                .zIndex(1)
            lyrics
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, -Self.lyricsExitRoom)
            controls
                .padding(.horizontal, Self.margin)
                .padding(.top, 6)
                .padding(.bottom, 30)
        }
    }
}
