import AudioEngine
import ColorEngine
import Foundation
import KreoCore

public enum VisualizerMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case beatPulseRipple = "beat_pulse_ripple"
    case spectrumBars = "spectrum_bars"
    case songAuraFlash = "song_aura_flash"
    case screenAmbilight = "screen_ambilight"
    case triZone = "tri_zone"
    case beatWave = "beat_wave"
    case beatDrops = "beat_drops"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .beatPulseRipple: return "Beat Pulse & Ripple"
        case .spectrumBars: return "32/64-Band Spectrum"
        case .songAuraFlash: return "Song Aura & Flash"
        case .screenAmbilight: return "Screen Ambilight"
        case .triZone: return "Bass / Mid / Treble"
        case .beatWave: return "Beat Wave"
        case .beatDrops: return "Beat Drops"
        }
    }

    public var description: String {
        switch self {
        case .beatPulseRipple: return "Expands shockwave rings from the center on every beat hit"
        case .spectrumBars: return "Maps 32/64-band FFT frequencies across all keyboard columns"
        case .songAuraFlash: return "Sweeps song artwork colors and surges brightness on beats"
        case .screenAmbilight: return "Mirrors live on-screen colors spatially across every key and pulses on beats"
        case .triZone: return "Splits keyboard into Bass, Vocals/Mids, and Treble zones"
        case .beatWave: return "Diagonal color wave that accelerates on kick hits"
        case .beatDrops: return "Vertical beat-triggered color drops cascading down key rows"
        }
    }
}

public final class VisualizerEngine: @unchecked Sendable {
    private struct Ripple {
        var radius: Double
        var intensity: Double
        var color: LEDColor
    }

    private struct Drop {
        var col: Int
        var rowPos: Double
        var speed: Double
        var color: LEDColor
        var intensity: Double
    }

    private var ripples: [Ripple] = []
    private var drops: [Drop] = []
    private var phase: Double = 0
    private var lastBeatCount: Int = -1
    private var idlePhase: Double = 0

    public init() {}

    public func renderFrame(
        mode: VisualizerMode,
        metrics: AudioFrameMetrics,
        palette: SongPalette,
        brightness: Double,
        dt: Double,
        layout: KeyboardLayout = KreoKeyMatrix.swarm75Layout,
        screenGrid: [LEDColor]? = nil
    ) -> [LEDColor] {
        let clampedDT = min(max(dt, 0.004), 0.1)
        let masterBrightness = min(max(brightness, 0.05), 1.0)
        let totalCols = max(1, layout.cols)
        let totalRows = max(1, layout.rows)

        let beatFired = metrics.beatTriggered && metrics.beatCount != lastBeatCount
        if beatFired {
            lastBeatCount = metrics.beatCount
            let rippleColor = (metrics.beatCount % 2 == 0) ? palette.primary : palette.accent
            ripples.append(Ripple(radius: 0.02, intensity: 1.0, color: rippleColor))
            if ripples.count > 5 { ripples.removeFirst() }

            // Spawn a few vertical drops on beat
            let dropCount = 3 + (metrics.beatCount % 3)
            for idx in 0..<dropCount {
                let col = (metrics.beatCount * 5 + idx * 5) % totalCols
                let c = (idx % 2 == 0) ? palette.accent : palette.primary
                drops.append(Drop(col: col, rowPos: 0.0, speed: 6.0 + metrics.bass * 6.0, color: c, intensity: 1.0))
            }
            if drops.count > 24 { drops.removeFirst(drops.count - 24) }
        }

        // Also spawn subtle treble sparkles in drops mode
        if mode == .beatDrops && metrics.treble > 0.52 && drops.count < 18 {
            let col = Int((phase * 17.0).truncatingRemainder(dividingBy: Double(totalCols)))
            drops.append(Drop(col: abs(col), rowPos: 0.0, speed: 8.5, color: palette.accent, intensity: metrics.treble))
        }

        // Advance ripples & drops
        for i in ripples.indices {
            ripples[i].radius += clampedDT * (1.25 + metrics.overallLevel * 0.9)
            ripples[i].intensity *= pow(0.18, clampedDT)
        }
        ripples.removeAll { $0.radius > 1.05 || $0.intensity < 0.03 }

        for i in drops.indices {
            drops[i].rowPos += clampedDT * drops[i].speed
            drops[i].intensity *= pow(0.32, clampedDT)
        }
        drops.removeAll { $0.rowPos > Double(totalRows) + 0.2 || $0.intensity < 0.04 }

        // Advance continuous wave phase (surges on beats)
        let speedBoost = metrics.isSilent ? 0.35 : (0.9 + metrics.overallLevel * 2.2 + metrics.beatEnvelope * 2.6)
        phase += clampedDT * speedBoost
        idlePhase += clampedDT * 0.85

        var frame = [LEDColor](repeating: .black, count: KreoKeyMatrix.totalLEDCount)
        let hasLiveScreenGrid = (screenGrid?.isEmpty == false)

        for key in layout.keys {
            let color: LEDColor
            if mode == .screenAmbilight {
                color = renderScreenAmbilight(
                    for: key,
                    layout: layout,
                    screenGrid: screenGrid,
                    metrics: metrics,
                    palette: palette
                )
            } else if metrics.isSilent {
                if hasLiveScreenGrid {
                    // When live Screen Colors is active, keep displaying live screen colors even while audio is paused/silent
                    color = renderScreenAmbilight(
                        for: key,
                        layout: layout,
                        screenGrid: screenGrid,
                        metrics: metrics,
                        palette: palette
                    )
                } else {
                    color = renderIdleColor(for: key, layout: layout, palette: palette)
                }
            } else {
                switch mode {
                case .beatPulseRipple:
                    color = renderBeatPulseRipple(for: key, layout: layout, metrics: metrics, palette: palette)
                case .spectrumBars:
                    color = renderSpectrumBar(for: key, layout: layout, metrics: metrics, palette: palette)
                case .songAuraFlash:
                    color = renderSongAuraFlash(for: key, layout: layout, metrics: metrics, palette: palette)
                case .screenAmbilight:
                    color = renderScreenAmbilight(for: key, layout: layout, screenGrid: screenGrid, metrics: metrics, palette: palette)
                case .triZone:
                    color = renderTriZone(for: key, layout: layout, metrics: metrics, palette: palette)
                case .beatWave:
                    color = renderBeatWave(for: key, layout: layout, metrics: metrics, palette: palette)
                case .beatDrops:
                    color = renderBeatDrops(for: key, metrics: metrics, palette: palette)
                }
            }
            if key.ledIndex >= 0 && key.ledIndex < frame.count {
                frame[key.ledIndex] = color.scaled(by: masterBrightness)
            }
        }

        // Fill unmapped spacebar/stabilizer LED slots (23, 29, 41, 47) with Spacebar color without overwriting mapped keys
        if let spaceKey = layout.keys.first(where: { $0.id == "SPACE" }),
           spaceKey.ledIndex >= 0,
           spaceKey.ledIndex < frame.count {
            let spaceColor = frame[spaceKey.ledIndex]
            for slot in [23, 29, 41, 47] where slot < frame.count && frame[slot] == .black {
                frame[slot] = spaceColor
            }
        }

        return frame
    }

    private func renderIdleColor(for key: KeyDefinition, layout: KeyboardLayout, palette: SongPalette) -> LEDColor {
        let nx = key.normalizedX(widthUnits: layout.widthUnits)
        let ny = key.normalizedY(rowCount: layout.rows)
        let wave = 0.5 + 0.5 * sin(idlePhase + nx * 3.1 + ny * 1.4)
        let base = palette.secondary.blended(with: palette.primary, t: wave)
        let breathe = 0.18 + 0.14 * (0.5 + 0.5 * sin(idlePhase * 1.1))
        return base.scaled(by: breathe)
    }

    private func renderScreenAmbilight(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        screenGrid: [LEDColor]?,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let nx = min(max(key.normalizedX(widthUnits: layout.widthUnits), 0.0), 1.0)
        let ny = min(max(key.normalizedY(rowCount: layout.rows), 0.0), 1.0)

        let sampled: LEDColor
        if let grid = screenGrid,
           grid.count >= ScreenColorSampler.gridCols * ScreenColorSampler.gridRows {
            let gx = nx * Double(ScreenColorSampler.gridCols - 1)
            let gy = ny * Double(ScreenColorSampler.gridRows - 1)
            let x0 = Int(floor(gx))
            let y0 = Int(floor(gy))
            let x1 = min(ScreenColorSampler.gridCols - 1, x0 + 1)
            let y1 = min(ScreenColorSampler.gridRows - 1, y0 + 1)
            let tx = gx - Double(x0)
            let ty = gy - Double(y0)

            let c00 = grid[y0 * ScreenColorSampler.gridCols + x0]
            let c10 = grid[y0 * ScreenColorSampler.gridCols + x1]
            let c01 = grid[y1 * ScreenColorSampler.gridCols + x0]
            let c11 = grid[y1 * ScreenColorSampler.gridCols + x1]

            let top = c00.blended(with: c10, t: tx)
            let bottom = c01.blended(with: c11, t: tx)
            sampled = top.blended(with: bottom, t: ty)
        } else {
            // Live fallback palette sweep while waiting for first screen frame
            let t = min(max(0.5 * nx + 0.5 * (0.5 + 0.5 * sin(idlePhase + ny * 2.0)), 0.0), 1.0)
            sampled = t < 0.5
                ? palette.primary.blended(with: palette.secondary, t: t * 2.0)
                : palette.secondary.blended(with: palette.accent, t: (t - 0.5) * 2.0)
        }

        let level = metrics.isSilent
            ? 0.85
            : min(1.0, 0.72 + metrics.overallLevel * 0.18 + metrics.beatEnvelope * 0.26)
        return sampled.scaled(by: level)
    }

    private func renderBeatPulseRipple(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let ambientLevel = 0.18 + metrics.mids * 0.34 + metrics.beatEnvelope * 0.18
        var result = palette.secondary.scaled(by: ambientLevel)

        let dx = key.normalizedX(widthUnits: layout.widthUnits) - 0.48
        let dy = (key.normalizedY(rowCount: layout.rows) - 0.50) * 0.65
        let dist = sqrt(dx * dx + dy * dy)

        for ripple in ripples {
            let ringDist = abs(dist - ripple.radius)
            if ringDist < 0.22 {
                let falloff = pow(1.0 - ringDist / 0.22, 1.6) * ripple.intensity
                result = result.added(with: ripple.color, weight: falloff * 1.15)
            }
        }

        if dist < 0.24 && metrics.beatEnvelope > 0.05 {
            let centerBoost = (1.0 - dist / 0.24) * metrics.beatEnvelope * 0.85
            result = result.added(with: palette.accent, weight: centerBoost)
        }
        return result
    }

    private func renderSpectrumBar(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let totalBands = metrics.bands.count
        guard totalBands > 0 else { return .black }

        let totalCols = max(1, layout.cols)
        let totalRows = max(1, layout.rows)
        let col = min(max(key.col, 0), totalCols - 1)
        let start = (col * totalBands) / totalCols
        let end = max(start + 1, min(totalBands, ((col + 1) * totalBands) / totalCols))
        let slice = metrics.bands[start..<end]

        let sliceMean = slice.reduce(0, +) / Double(slice.count)
        let slicePeak = slice.max() ?? sliceMean
        let energy = 0.60 * slicePeak + 0.40 * sliceMean

        // Sub-band upper-half tilt for finer 32/64-band harmonic accenting per column
        let midIdx = start + max(1, (end - start) / 2)
        let lowerAvg = metrics.bands[start..<midIdx].reduce(0, +) / Double(max(1, midIdx - start))
        let upperAvg = metrics.bands[midIdx..<end].reduce(0, +) / Double(max(1, end - midIdx))
        let harmonicTilt = min(max((upperAvg - lowerAvg) * 1.4, 0.0), 0.55)

        let rowFromBottom = Double(max(0, totalRows - 1 - key.row))
        let litRows = energy * Double(totalRows)

        let fill = min(max(litRows - rowFromBottom, 0.0), 1.0)
        if fill <= 0.02 {
            let floorGlow = 0.06 + metrics.beatEnvelope * 0.08
            return palette.secondary.scaled(by: floorGlow)
        }

        let heightRatio = rowFromBottom / Double(max(1, totalRows - 1))
        var baseColor: LEDColor
        if heightRatio < 0.55 {
            baseColor = palette.primary.blended(with: palette.secondary, t: heightRatio / 0.55)
        } else {
            baseColor = palette.secondary.blended(with: palette.accent, t: (heightRatio - 0.55) / 0.45)
        }

        if harmonicTilt > 0.04 {
            baseColor = baseColor.blended(with: palette.accent, t: harmonicTilt)
        }
        if fill > 0.25 && litRows - rowFromBottom < 1.15 && metrics.beatEnvelope > 0.2 {
            baseColor = baseColor.blended(with: palette.accent, t: metrics.beatEnvelope * 0.7)
        }
        return baseColor.scaled(by: 0.25 + fill * 0.75)
    }

    private func renderSongAuraFlash(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let nx = key.normalizedX(widthUnits: layout.widthUnits)
        let ny = key.normalizedY(rowCount: layout.rows)
        let wave = 0.5 + 0.5 * sin(phase * 1.2 + nx * 4.2 - ny * 2.1)
        let base = palette.primary.blended(with: palette.secondary, t: wave)
        let beatFlash = metrics.beatEnvelope * (0.55 + 0.45 * sin(nx * 6.0 + phase))
        let withAccent = base.blended(with: palette.accent, t: min(1.0, beatFlash * 0.65))
        let level = min(1.0, 0.25 + metrics.overallLevel * 0.48 + metrics.beatEnvelope * 0.45)
        return withAccent.scaled(by: level)
    }

    private func renderTriZone(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let nx = key.normalizedX(widthUnits: layout.widthUnits)
        if key.row == 0 && layout.rows >= 6 || nx >= 0.80 {
            let sparkle = 0.16 + metrics.treble * 0.78 + metrics.beatEnvelope * 0.22
            return palette.accent.scaled(by: min(1.0, sparkle))
        } else if nx <= 0.24 || key.row >= layout.rows - 1 {
            let punch = 0.18 + metrics.bass * 0.55 + metrics.beatEnvelope * 0.55
            return palette.primary.scaled(by: min(1.0, punch))
        } else {
            let glow = 0.20 + metrics.mids * 0.65 + metrics.beatEnvelope * 0.20
            return palette.secondary.scaled(by: min(1.0, glow))
        }
    }

    private func renderBeatWave(
        for key: KeyDefinition,
        layout: KeyboardLayout,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        let diag = key.normalizedX(widthUnits: layout.widthUnits) * 1.15 + key.normalizedY(rowCount: layout.rows) * 0.75
        let t = 0.5 + 0.5 * sin(diag * 7.5 - phase * 2.4)
        let color: LEDColor
        if t < 0.5 {
            color = palette.primary.blended(with: palette.secondary, t: t * 2.0)
        } else {
            color = palette.secondary.blended(with: palette.accent, t: (t - 0.5) * 2.0)
        }
        let intensity = min(1.0, 0.25 + metrics.overallLevel * 0.45 + metrics.beatEnvelope * 0.45)
        return color.scaled(by: intensity)
    }

    private func renderBeatDrops(
        for key: KeyDefinition,
        metrics: AudioFrameMetrics,
        palette: SongPalette
    ) -> LEDColor {
        var result = palette.secondary.scaled(by: 0.12 + metrics.mids * 0.22)
        for drop in drops where drop.col == key.col {
            let d = abs(Double(key.row) - drop.rowPos)
            if d < 1.35 {
                let w = (1.0 - d / 1.35) * drop.intensity
                result = result.added(with: drop.color, weight: w)
            }
        }
        if key.id == "SPACE" && metrics.beatEnvelope > 0.1 {
            result = result.added(with: palette.primary, weight: metrics.beatEnvelope * 0.8)
        }
        return result
    }
}
