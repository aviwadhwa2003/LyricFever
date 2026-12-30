//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkBackdropImageProcessor.swift,
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

import CoreGraphics
import Foundation

extension AppleMusicLyrics {
    enum ArtworkBackdropImageProcessor {
        static func prepare(
            _ sourceImage: CGImage,
            maximumDimension: Int
        ) -> CGImage? {
            guard maximumDimension > 0,
                  sourceImage.width > 0,
                  sourceImage.height > 0
            else {
                return nil
            }

            let sourceMaximumDimension = max(sourceImage.width, sourceImage.height)
            let preparedImage: CGImage
            if sourceMaximumDimension > maximumDimension {
                let downsampleScale = CGFloat(maximumDimension)
                    / CGFloat(sourceMaximumDimension)
                let destinationWidth = max(
                    1,
                    Int((CGFloat(sourceImage.width) * downsampleScale).rounded())
                )
                let destinationHeight = max(
                    1,
                    Int((CGFloat(sourceImage.height) * downsampleScale).rounded())
                )
                guard let downsampledImage = draw(
                    sourceImage,
                    width: destinationWidth,
                    height: destinationHeight
                ) else {
                    return nil
                }
                preparedImage = downsampledImage
            } else {
                preparedImage = sourceImage
            }

            return preparedImage
        }

        private static func draw(
            _ sourceImage: CGImage,
            width: Int,
            height: Int
        ) -> CGImage? {
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: nil,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                          | CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else {
                return nil
            }

            context.interpolationQuality = .high
            context.draw(
                sourceImage,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            return context.makeImage()
        }
    }
}
