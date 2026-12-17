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

        /// How strongly the warp is pushed, before it is limited so it never folds over itself.
        private static let maximumAmplitude: Float = 1.8
        /// The smallest local area scale the warp may have: below this a region would be squeezed
        /// almost to a line and the backdrop would show a crease instead of a soft shape.
        private static let minimumAreaScale: Float = 0.3

        /// The displacement of the point (x, y) at unit amplitude. Zero on the border.
        private static func displacement(x: Float, y: Float, variant v: Float) -> SIMD2<Float> {
            let edge = sin(Float.pi * x) * sin(Float.pi * y)
            let phase = v * 1.3
            let dx = (0.16 * sin(2.3 * y + phase) + 0.06 * sin(5.1 * x + 2 * phase)) * edge
            let dy = (0.16 * cos(2.1 * x + phase * 0.7) + 0.06 * cos(4.7 * y + 1.5 * phase)) * edge
            return SIMD2(dx, dy)
        }

        /// The largest amplitude (up to `maximumAmplitude`) for which the warp keeps every local
        /// area scale above `minimumAreaScale`, found by sampling the Jacobian.
        private static func amplitude(forVariant v: Float) -> Float {
            let samples = 28
            let h: Float = 1e-3
            var amplitude = maximumAmplitude
            while amplitude > 0.5 {
                var smallest = Float.greatestFiniteMagnitude
                for i in 1 ..< samples {
                    for j in 1 ..< samples {
                        let x = Float(i) / Float(samples), y = Float(j) / Float(samples)
                        let dxPlus = displacement(x: x + h, y: y, variant: v), dxMinus = displacement(x: x - h, y: y, variant: v)
                        let dyPlus = displacement(x: x, y: y + h, variant: v), dyMinus = displacement(x: x, y: y - h, variant: v)
                        let ddx = (dxPlus - dxMinus) / (2 * h) * amplitude
                        let ddy = (dyPlus - dyMinus) / (2 * h) * amplitude
                        smallest = min(smallest, (1 + ddx.x) * (1 + ddy.y) - ddy.x * ddx.y)
                    }
                }
                if smallest >= minimumAreaScale { break }
                amplitude -= 0.05
            }
            return amplitude
        }

        /// A regular grid for the source, and the same grid with its inner points pushed around by a
        /// smooth field for the destination. The border stays put so the image always fills the view.
        private static func surfaces(segmentCount: Int, variant: Int) -> ControlPointSurfaces {
            let side = segmentCount + 1
            let v = Float(min(variantCount - 1, max(0, variant)))
            let strength = amplitude(forVariant: v)
            var source: [SIMD2<Float>] = []
            var destination: [SIMD2<Float>] = []
            for row in 0 ..< side {
                for column in 0 ..< side {
                    let x = Float(column) / Float(side - 1)
                    let y = Float(row) / Float(side - 1)
                    let point = SIMD2<Float>(x, y)
                    source.append(point)
                    destination.append(point + strength * displacement(x: x, y: y, variant: v))
                }
            }
            return ControlPointSurfaces(source: source, destination: destination)
        }
    }
}
