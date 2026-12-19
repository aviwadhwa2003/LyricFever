//
//  ImageColorGeneration.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-08-07.
//

import AppKit


#if os(macOS)
/// Background colours modelled on the ones Spotify sends with its lyrics: the hue and saturation of the
/// artwork's most prominent vivid colour, at a fixed luminance so white text reads the same on every album.
/// Grayscale artwork gets Spotify's neutral gray (#757575).
private enum BackgroundColor {
    /// Spotify's colours all sit between 0.175 and 0.184
    static let luminance = 0.178
    static let acceptedLuminance = 0.170...0.188

    static let sampleSize = 48
    static let clusterCount = 8
    /// Clusters covering less of the artwork than this are ignored
    static let minimumShare = 0.03
    /// OKLab chroma below this counts as gray
    static let grayChroma = 0.02
    static let chromaWeight = 1.5
    /// OKLab lightness below this is penalised: the hue of near-black pixels is mostly noise
    static let darkLightness = 0.25
    static let darkPenalty = 0.3

    typealias RGB = SIMD3<Double>

    static func linear(_ x: Double) -> Double {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    static func relativeLuminance(_ color: RGB) -> Double {
        0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
    }

    static func oklab(_ color: RGB) -> SIMD3<Double> {
        let r = linear(color.x), g = linear(color.y), b = linear(color.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func pixels(of image: CGImage) -> [RGB] {
        let size = sampleSize
        var buffer = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = buffer.withUnsafeMutableBytes { bytes -> Bool in
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return [] }
        return (0..<size * size).map {
            RGB(Double(buffer[$0 * 4]), Double(buffer[$0 * 4 + 1]), Double(buffer[$0 * 4 + 2])) / 255
        }
    }

    /// K-means in OKLab. Seeded from the image itself (not randomly), so a cover always gives the same colour.
    static func clusters(of pixels: [RGB]) -> [(rgb: RGB, lab: SIMD3<Double>, share: Double)] {
        let labs = pixels.map(oklab)
        func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
            let difference = a - b
            return (difference * difference).sum()
        }
        let mean = labs.reduce(SIMD3<Double>.zero, +) / Double(labs.count)
        var centers = [labs.min { distance($0, mean) < distance($1, mean) }!]
        var nearest = labs.map { distance($0, centers[0]) }
        while centers.count < clusterCount {
            let farthest = nearest.indices.max { nearest[$0] < nearest[$1] }!
            centers.append(labs[farthest])
            for i in nearest.indices {
                nearest[i] = min(nearest[i], distance(labs[i], labs[farthest]))
            }
        }
        var assignments = [Int](repeating: 0, count: labs.count)
        for _ in 0..<12 {
            for i in labs.indices {
                assignments[i] = centers.indices.min { distance(labs[i], centers[$0]) < distance(labs[i], centers[$1]) }!
            }
            var sums = [SIMD3<Double>](repeating: .zero, count: clusterCount)
            var counts = [Double](repeating: 0, count: clusterCount)
            for i in labs.indices {
                sums[assignments[i]] += labs[i]
                counts[assignments[i]] += 1
            }
            for c in 0..<clusterCount where counts[c] > 0 {
                centers[c] = sums[c] / counts[c]
            }
        }
        var sums = [RGB](repeating: .zero, count: clusterCount)
        var counts = [Double](repeating: 0, count: clusterCount)
        for i in pixels.indices {
            sums[assignments[i]] += pixels[i]
            counts[assignments[i]] += 1
        }
        return (0..<clusterCount).compactMap { c in
            guard counts[c] > 0 else { return nil }
            return (sums[c] / counts[c], centers[c], counts[c] / Double(pixels.count))
        }
    }

    /// Keeps the hue while darkening or lightening to the target luminance. Colours like pure blue can't
    /// get there at full brightness, so those are blended toward white.
    static func normalized(_ color: RGB) -> RGB {
        let brightest = color.max()
        let full = brightest > 0 ? color / brightest : RGB(repeating: 1)
        let tooDark = relativeLuminance(full) < luminance
        func candidate(_ amount: Double) -> RGB {
            tooDark ? full + (RGB(repeating: 1) - full) * amount : full * amount
        }
        var low = 0.0, high = 1.0
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if relativeLuminance(candidate(middle)) < luminance {
                low = middle
            } else {
                high = middle
            }
        }
        return candidate(high)
    }

    static func color(for image: CGImage) -> RGB? {
        let pixels = pixels(of: image)
        guard !pixels.isEmpty else { return nil }
        var best: RGB?
        var bestScore = 0.0
        for cluster in clusters(of: pixels) where cluster.share >= minimumShare {
            let chroma = (cluster.lab.y * cluster.lab.y + cluster.lab.z * cluster.lab.z).squareRoot()
            guard chroma >= grayChroma else { continue }
            let score = cluster.share * pow(chroma, chromaWeight) * (cluster.lab.x < darkLightness ? darkPenalty : 1)
            if score > bestScore {
                bestScore = score
                best = cluster.rgb
            }
        }
        return normalized(best ?? RGB(repeating: 0.5))
    }
}

extension NSImage {
    func findSpotifyLikeBackgroundColor() -> Int32? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let color = BackgroundColor.color(for: cgImage) else {
            return nil
        }
        let bytes = (color * 255).rounded(.toNearestOrAwayFromZero)
        return Int32(bitPattern: UInt32(bytes.x) << 16 | UInt32(bytes.y) << 8 | UInt32(bytes.z))
    }
}

extension Int32 {
    /// Whether a stored 0xRRGGBB background colour is as bright as Spotify's. Colours generated by older
    /// versions mostly aren't, and get regenerated.
    var hasSpotifyLikeLuminance: Bool {
        let value = UInt32(bitPattern: self)
        let color = BackgroundColor.RGB(Double(value >> 16 & 0xFF), Double(value >> 8 & 0xFF), Double(value & 0xFF)) / 255
        return BackgroundColor.acceptedLuminance.contains(BackgroundColor.relativeLuminance(color))
    }
}

extension NSColor {
    var hexString: String? {
        guard let rgbColor = self.usingColorSpace(.sRGB) else {
            return nil
        }
        let red = Int(rgbColor.redComponent * 255)
        let green = Int(rgbColor.greenComponent * 255)
        let blue = Int(rgbColor.blueComponent * 255)
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
    
    convenience init?(hexString hex: String) {
        if hex.count != 7 { // The '#' included
            return nil
        }
            
        let hexColor = String(hex.dropFirst())
        
        let scanner = Scanner(string: hexColor)
        var hexNumber: UInt64 = 0
        
        if !scanner.scanHexInt64(&hexNumber) {
            return nil
        }
        
        let r = CGFloat((hexNumber & 0xff0000) >> 16) / 255
        let g = CGFloat((hexNumber & 0x00ff00) >> 8) / 255
        let b = CGFloat(hexNumber & 0x0000ff) / 255
        
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}
#endif

