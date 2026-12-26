//
//  ButtonState.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-04.
//

import SwiftUI

@MainActor
enum ButtonState {
    case enabled
    case disabled
    case loading
    case clickable
    case missing
    
    var fillStyle: AnyShapeStyle {
        switch self {
            case .enabled:
                if let bg = ViewModel.shared.currentBackground {
                    // Use the color with desired opacity
                    return AnyShapeStyle(bg.opacity(0.8))
                } else {
                    // Fall back to a material; set opacity on the shape usage, not here
                    return AnyShapeStyle(.primary)
                }
            case .disabled:
                // Flat (not a material) on purpose — .thickMaterial blurs/tints whatever's
                // behind it, so against a strongly-colored background (e.g. fullscreen view
                // tinted by album art) it just reads as another shade of that color instead of
                // a recognizably "off" button. A fixed dark tint stays recessed-looking
                // regardless of backdrop.
                return AnyShapeStyle(Color.black.opacity(0.25))
            case .clickable, .loading, .missing:
                return AnyShapeStyle(Color.white.opacity(0.15))
        }
    }
}
