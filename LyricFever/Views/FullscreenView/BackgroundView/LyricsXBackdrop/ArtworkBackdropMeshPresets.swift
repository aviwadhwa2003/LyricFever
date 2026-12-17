//
//  ArtworkBackdropMeshPresets.swift
//  Lyric Fever
//
//  Written for Lyric Fever, not part of LyricsX. LyricsX ships the mesh tables extracted from
//  Apple's framework here; those are deliberately not used. These are smooth warps generated
//  from a few sine terms, with the same interface so the rest of the pipeline is unchanged.
//

import Foundation
import simd

extension AppleMusicLyrics {
    enum ArtworkBackdropMeshPresets {
        static let variantCount = 5

        struct ControlPointSurfaces {
            let source: [SIMD2<Float>]
            let destination: [SIMD2<Float>]
        }

        static func controlPointCountPerSide(segmentCount: Int) -> Int {
            segmentCount + 1
        }

        static func controlPoints(variant: Int) -> (source: [SIMD2<Float>], destination: [SIMD2<Float>]) {
            let surfaces = surfaces(segmentCount: 5, variant: variant)
            return (surfaces.source, surfaces.destination)
        }

        static func controlPoints(segmentCount: Int, variant: Int) -> ControlPointSurfaces? {
            guard segmentCount >= 2 else { return nil }
            return surfaces(segmentCount: segmentCount, variant: variant)
        }

        /// A regular grid for the source, and the same grid with its inner points pushed around by a
        /// smooth field for the destination. The border stays put so the image always fills the view.
        private static func surfaces(segmentCount: Int, variant: Int) -> ControlPointSurfaces {
            let side = segmentCount + 1
            let v = Float(min(variantCount - 1, max(0, variant)))
            var source: [SIMD2<Float>] = []
            var destination: [SIMD2<Float>] = []
            for row in 0 ..< side {
                for column in 0 ..< side {
                    let x = Float(column) / Float(side - 1)
                    let y = Float(row) / Float(side - 1)
                    let point = SIMD2<Float>(x, y)
                    source.append(point)
                    // Zero on the border, largest in the middle.
                    let edge = sin(Float.pi * x) * sin(Float.pi * y)
                    let phase = v * 1.3
                    let dx = 0.16 * sin(2.3 * y + phase) * edge + 0.06 * sin(5.1 * x + 2 * phase) * edge
                    let dy = 0.16 * cos(2.1 * x + phase * 0.7) * edge + 0.06 * cos(4.7 * y + 1.5 * phase) * edge
                    destination.append(point + SIMD2<Float>(dx, dy))
                }
            }
            return ControlPointSurfaces(source: source, destination: destination)
        }
    }
}
