//
//  SongControlButton.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-05.
//

import SwiftUI

struct SongControlButton: View {
    let systemImage: String
    var wiggle: Bool = true
    var bounceSpeed: Double = 2
    let action: () -> Void
    @State private var toggled = false
    @State private var isHovering = false

    var body: some View {
        Button {
            toggled.toggle()
            // The scripting (AppleScript) calls these actions make are now dispatched off the
            // main thread at their source (see SpotifyPlayer/AppleMusicPlayer), so calling
            // action() here no longer blocks this run loop turn or delays the bounce above.
            action()
        } label: {
            Image(systemName: systemImage)
                .frame(width: 20)
//                .frame(width: 25, height: 18)
        }
        .environment(\.colorScheme, .dark)
//        .background {
//            RoundedRectangle(cornerRadius: 10)
//                .fill(.gray.opacity(isHovering ? 0.5 : 0.0))
//        }
//        .onHover { hovering in
//            isHovering = hovering
//        }
        .buttonStyle(.accessoryBar)
//        .tint(.secondary)
        // .wholeSymbol (not .byLayer) so multi-layer icons like backward.fill/forward.fill
        // move as one quick, single bounce instead of each triangle bouncing in a staggered
        // sequence, which read as springier/more elaborate than intended.
        .symbolEffect(.bounce.down.wholeSymbol, options: .speed(bounceSpeed), value: wiggle ? toggled : false)
//        .padding(2) // small outer padding to match accessory bar spacing
    }
}
