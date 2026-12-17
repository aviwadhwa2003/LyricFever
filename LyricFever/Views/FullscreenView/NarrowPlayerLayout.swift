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
    /// The side margin of the header and the controls.
    static var margin: CGFloat { 26 }

    let header: Header
    let lyrics: Lyrics
    let controls: Controls

    init(@ViewBuilder header: () -> Header, @ViewBuilder lyrics: () -> Lyrics, @ViewBuilder controls: () -> Controls) {
        self.header = header()
        self.lyrics = lyrics()
        self.controls = controls()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Self.margin)
                .padding(.top, 26)
            lyrics
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            controls
                .padding(.horizontal, Self.margin)
                .padding(.top, 6)
                .padding(.bottom, 30)
        }
    }
}
