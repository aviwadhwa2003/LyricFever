//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkGradientConfiguration.swift,
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import Foundation

extension AppleMusicLyrics {
    enum ArtworkGradientRenderingPolicy {
        /// Music draws its Now Playing backdrop at 30 FPS, and the backdrop is a
        /// slow warp over a quarter-resolution canvas — doubling the rate buys no
        /// visible smoothness, it just re-runs the whole blur chain twice as often
        /// and blocks the main thread in `nextDrawable` against the compositor.
        /// The motion itself is wall-clock driven (`ArtworkGradientAnimationClock`
        /// plus `animationTimeScale`), so it runs at the same speed either way.
        static let backdropFramesPerSecond = 30

        static func preferredFramesPerSecond(
            screenMaximumFramesPerSecond: Int?
        ) -> Int {
            guard let screenMaximumFramesPerSecond,
                  screenMaximumFramesPerSecond > 0
            else {
                return backdropFramesPerSecond
            }

            return min(backdropFramesPerSecond, screenMaximumFramesPerSecond)
        }
    }

    struct ArtworkGradientAnimationClock {
        private(set) var accumulatedElapsedTime: TimeInterval = 0
        private var resumeTimestamp: TimeInterval?

        mutating func setPaused(_ shouldPause: Bool, timestamp: TimeInterval) {
            if shouldPause {
                guard let resumeTimestamp else { return }
                accumulatedElapsedTime += max(0, timestamp - resumeTimestamp)
                self.resumeTimestamp = nil
            } else if resumeTimestamp == nil {
                resumeTimestamp = timestamp
            }
        }

        func elapsedTime(at timestamp: TimeInterval) -> TimeInterval {
            guard let resumeTimestamp else { return accumulatedElapsedTime }
            return accumulatedElapsedTime + max(0, timestamp - resumeTimestamp)
        }
    }
}
