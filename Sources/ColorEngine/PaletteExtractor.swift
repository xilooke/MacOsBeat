import AppKit
import CoreGraphics
import Foundation
import KreoCore

public struct SongPalette: Equatable, Codable, Sendable {
    public var primary: LEDColor
    public var secondary: LEDColor
    public var accent: LEDColor

    public init(primary: LEDColor, secondary: LEDColor, accent: LEDColor) {
        self.primary = primary
        self.secondary = secondary
        self.accent = accent
    }

    public static let defaultWarmOrange = SongPalette(
        primary: LEDColor(255, 136, 56),    // Warm light orange
        secondary: LEDColor(255, 192, 134), // Soft apricot
        accent: LEDColor(255, 246, 236)     // Warm crisp white
    )

    public func blended(toward target: SongPalette, t: Double) -> SongPalette {
        SongPalette(
            primary: primary.blended(with: target.primary, t: t),
            secondary: secondary.blended(with: target.secondary, t: t),
            accent: accent.blended(with: target.accent, t: t)
        )
    }

    public static func presets() -> [(name: String, palette: SongPalette)] {
        [
            ("Light Orange & White", SongPalette(primary: LEDColor(255, 136, 56), secondary: LEDColor(255, 192, 134), accent: LEDColor(255, 246, 236))),
            ("Creamsicle", SongPalette(primary: LEDColor(255, 158, 92), secondary: LEDColor(255, 214, 174), accent: LEDColor(255, 255, 255))),
            ("Warm Apricot", SongPalette(primary: LEDColor(255, 145, 77), secondary: LEDColor(255, 198, 153), accent: LEDColor(255, 247, 239))),
            ("Golden Amber", SongPalette(primary: LEDColor(255, 162, 58), secondary: LEDColor(255, 214, 140), accent: LEDColor(255, 250, 235))),
            ("Peach Cream", SongPalette(primary: LEDColor(255, 138, 108), secondary: LEDColor(255, 194, 174), accent: LEDColor(255, 246, 242))),
            ("Ivory & Tangerine", SongPalette(primary: LEDColor(255, 246, 236), secondary: LEDColor(255, 178, 114), accent: LEDColor(255, 126, 48)))
        ]
    }
}

public enum PaletteExtractor {
    private struct Bucket {
        var rSum: Double = 0
        var gSum: Double = 0
        var bSum: Double = 0
        var count: Int = 0
        var score: Double = 0
    }

    public static func extract(from image: NSImage) -> SongPalette? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return extract(from: cgImage)
    }

    public static func extract(from cgImage: CGImage) -> SongPalette? {
        let width = 32
        let height = 32
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        return extract(fromRGBA: rgba, pixelCount: width * height)
    }

    public static func extract(
        fromBGRA baseAddress: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> SongPalette? {
        guard width > 0, height > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let rowPtr = baseAddress.advanced(by: y * bytesPerRow)
            for x in 0..<width {
                let src = x * 4
                let dst = (y * width + x) * 4
                rgba[dst] = rowPtr[src + 2]     // R
                rgba[dst + 1] = rowPtr[src + 1] // G
                rgba[dst + 2] = rowPtr[src]     // B
                rgba[dst + 3] = 255
            }
        }
        return extract(fromRGBA: rgba, pixelCount: width * height)
    }

    /// Samples a normalized `gridCols x gridRows` spatial color grid from a live BGRA frame.
    public static func sampleSpatialGrid(
        fromBGRA baseAddress: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        gridCols: Int = 16,
        gridRows: Int = 6
    ) -> [LEDColor] {
        guard width > 0, height > 0, gridCols > 0, gridRows > 0 else { return [] }
        var grid = [LEDColor](repeating: .black, count: gridCols * gridRows)

        for gy in 0..<gridRows {
            let yStart = (gy * height) / gridRows
            let yEnd = max(yStart + 1, ((gy + 1) * height) / gridRows)
            for gx in 0..<gridCols {
                let xStart = (gx * width) / gridCols
                let xEnd = max(xStart + 1, ((gx + 1) * width) / gridCols)
                var rSum = 0.0, gSum = 0.0, bSum = 0.0
                var samples = 0.0
                for y in yStart..<yEnd {
                    let rowPtr = baseAddress.advanced(by: y * bytesPerRow)
                    for x in xStart..<xEnd {
                        let px = x * 4
                        rSum += Double(rowPtr[px + 2]) / 255.0
                        gSum += Double(rowPtr[px + 1]) / 255.0
                        bSum += Double(rowPtr[px]) / 255.0
                        samples += 1.0
                    }
                }
                if samples > 0 {
                    let raw = LEDColor(red: rSum / samples, green: gSum / samples, blue: bSum / samples)
                    grid[gy * gridCols + gx] = raw.boostedVibrancy(minSaturation: 0.25, minValue: 0.12)
                }
            }
        }
        return grid
    }

    public static func extract(fromRGBA rgba: [UInt8], pixelCount: Int) -> SongPalette? {
        guard rgba.count >= pixelCount * 4, pixelCount > 0 else { return nil }

        var vibrantBuckets = [Int: Bucket]()
        var fallbackBuckets = [Int: Bucket]()

        for i in 0..<pixelCount {
            let base = i * 4
            let a = rgba[base + 3]
            if a < 128 { continue }

            let r = rgba[base]
            let g = rgba[base + 1]
            let b = rgba[base + 2]
            let color = LEDColor(r, g, b)
            let (_, s, v) = color.toHSV()

            let bin = ((Int(r) >> 5) << 6) | ((Int(g) >> 5) << 3) | (Int(b) >> 5)
            let midLumWeight = 1.0 - abs(v - 0.62) * 0.6

            var fb = fallbackBuckets[bin] ?? Bucket()
            fb.rSum += color.rf
            fb.gSum += color.gf
            fb.bSum += color.bf
            fb.count += 1
            fb.score += (0.3 + s) * max(0.25, v)
            fallbackBuckets[bin] = fb

            if v >= 0.16 && !(s < 0.10 && v < 0.25) {
                var vb = vibrantBuckets[bin] ?? Bucket()
                vb.rSum += color.rf
                vb.gSum += color.gf
                vb.bSum += color.bf
                vb.count += 1
                vb.score += (0.35 + s * 1.45) * max(0.35, midLumWeight)
                vibrantBuckets[bin] = vb
            }
        }

        let source = vibrantBuckets.count >= 2 ? vibrantBuckets : fallbackBuckets
        guard !source.isEmpty else { return nil }

        let sortedColors = source.values
            .sorted { $0.score > $1.score }
            .map { bucket -> LEDColor in
                let inv = 1.0 / Double(max(1, bucket.count))
                return LEDColor(
                    red: bucket.rSum * inv,
                    green: bucket.gSum * inv,
                    blue: bucket.bSum * inv
                ).boostedVibrancy(minSaturation: 0.28, minValue: 0.62)
            }

        guard let primary = sortedColors.first else { return nil }

        let secondary = sortedColors.first(where: { colorDistance($0, primary) > 0.24 })
            ?? softenLight(primary)

        let accent = sortedColors.first(where: {
            colorDistance($0, primary) > 0.30 && colorDistance($0, secondary) > 0.22
        }) ?? LEDColor(255, 246, 236)

        return SongPalette(primary: primary, secondary: secondary, accent: accent)
    }

    private static func colorDistance(_ a: LEDColor, _ b: LEDColor) -> Double {
        let dr = a.rf - b.rf
        let dg = a.gf - b.gf
        let db = a.bf - b.bf
        return sqrt(dr * dr + dg * dg + db * db)
    }

    private static func softenLight(_ c: LEDColor) -> LEDColor {
        let (h, s, v) = c.toHSV()
        return LEDColor.fromHSV(h: h + 0.06, s: max(0.22, s * 0.65), v: min(1.0, max(v, 0.88)))
    }
}
