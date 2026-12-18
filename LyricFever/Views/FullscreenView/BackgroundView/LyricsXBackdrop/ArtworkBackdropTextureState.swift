//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkBackdropPipeline.swift (the ArtworkBackdropTextureState struct only),
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import Metal

extension AppleMusicLyrics {
    struct ArtworkBackdropTextureState {
        let texture: MTLTexture
        let averageLuminosity: Float

        var aspectRatio: Float {
            Float(texture.width) / Float(max(1, texture.height))
        }
    }
}
