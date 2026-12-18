//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkBackdropRenderingProfile.swift,
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import Metal
import MetalPerformanceShaders

extension AppleMusicLyrics {
    enum ArtworkBackdropRenderingProfile {
        static let preferredDrawablePixelFormats: [MTLPixelFormat] = [
            .bgr10a2Unorm,
            .bgra8Unorm,
        ]

        static let gaussianBlurOptions: MPSKernelOptions = [
            .allowReducedPrecision,
            .disableInternalTiling,
        ]

        static let gaussianBlurEdgeMode: MPSImageEdgeMode = .zero
    }
}
