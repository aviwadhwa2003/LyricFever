// Generated using AI to avoid using Apple's preset code

import simd

extension AppleMusicLyrics {
    /// Procedurally generated mesh warp presets for blurring and distorting
    /// backdrop artwork without relying on static extracted preset tables.
    enum ArtworkBackdropMeshPresets {
        static let variantCount = 5

        struct ControlPointSurfaces {
            let source: [SIMD2<Float>]
            let destination: [SIMD2<Float>]
        }

        /// Control-point count per side for a grid of `segmentCount` cells.
        static func controlPointCountPerSide(segmentCount: Int) -> Int {
            segmentCount + 1
        }

        /// Returns a procedural five-segment (6 × 6 control point) grid for the given `variant`[cite: 1].
        static func controlPoints(variant: Int) -> (
            source: [SIMD2<Float>],
            destination: [SIMD2<Float>]
        ) {
            let surfaces = makeProceduralSurfaces(segmentCount: 5, variant: variant)
            return (surfaces.source, surfaces.destination)
        }

        /// Returns procedural control points for `segmentCount` (`5` or `8`) and `variant`[cite: 1].
        static func controlPoints(segmentCount: Int, variant: Int) -> ControlPointSurfaces? {
            switch segmentCount {
            case 5, 8:
                return makeProceduralSurfaces(segmentCount: segmentCount, variant: variant)
            default:
                return nil
            }
        }

        private static func clampedVariant(_ variant: Int) -> Int {
            min(variantCount - 1, max(0, variant))
        }

        private static func makeProceduralSurfaces(
            segmentCount: Int,
            variant: Int
        ) -> ControlPointSurfaces {
            let index = clampedVariant(variant)
            let perSide = controlPointCountPerSide(segmentCount: segmentCount)
            let total = perSide * perSide

            var source: [SIMD2<Float>] = []
            var destination: [SIMD2<Float>] = []
            source.reserveCapacity(total)
            destination.reserveCapacity(total)

            // Distinct per-variant phase & harmonic offsets so each index (0..<variantCount)
            // produces a recognizable, smooth organic warp pattern.
            let seed = Float(index)
            let phaseX = seed * 1.37 + 0.4
            let phaseY = seed * 1.91 + 1.1
            let freqX: Float = 1.5 + (seed * 0.25)
            let freqY: Float = 1.5 + ((Float(variantCount - 1) - seed) * 0.25)
            let amplitude: Float = segmentCount == 8 ? 0.055 : 0.075

            for row in 0..<perSide {
                let v = Float(row) / Float(segmentCount)
                for col in 0..<perSide {
                    let u = Float(col) / Float(segmentCount)
                    let base = SIMD2<Float>(u, v)
                    source.append(base)

                    // Pin outer edges to avoid tearing or exposing unwarped borders.
                    let isBorder = row == 0 || row == perSide - 1 || col == 0 || col == perSide - 1
                    if isBorder {
                        destination.append(base)
                        continue
                    }

                    // Attenuate displacement smoothly toward the outer boundary.
                    let edgeWeightX = sin(u * .pi)
                    let edgeWeightY = sin(v * .pi)
                    let edgeEnvelope = edgeWeightX * edgeWeightY

                    let waveX = sin(u * .pi * freqX + phaseX) * cos(v * .pi * freqY - phaseY * 0.7)
                    let waveY = cos(u * .pi * freqY - phaseX * 0.8) * sin(v * .pi * freqX + phaseY * 0.6)

                    let offset = SIMD2<Float>(waveX, waveY) * amplitude * edgeEnvelope
                    destination.append(base + offset)
                }
            }

            return ControlPointSurfaces(source: source, destination: destination)
        }
    }
}
