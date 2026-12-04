import Foundation
import KreoCore

public enum ColorSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "auto"
    case warmTheme = "warm_theme"
    case albumArt = "album_art"
    case audioSpectrum = "audio_spectrum"
    case screenColors = "screen_colors"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Song Art + Warm Orange)"
        case .warmTheme: return "Light Orange & White"
        case .albumArt: return "Song Album Art"
        case .audioSpectrum: return "Warm Audio Spectrum"
        case .screenColors: return "Screen Colors"
        case .custom: return "Custom Palette"
        }
    }

    public var shortLabel: String {
        switch self {
        case .auto: return "Auto"
        case .warmTheme: return "Orange & White"
        case .albumArt: return "Album Art"
        case .audioSpectrum: return "Warm Audio"
        case .screenColors: return "Screen"
        case .custom: return "Custom"
        }
    }
}

public final class ColorSourceCoordinator: @unchecked Sendable {
    public private(set) var currentPalette: SongPalette = .defaultWarmOrange
    public private(set) var targetPalette: SongPalette = .defaultWarmOrange
    public private(set) var activeSourceDescription: String = "Light Orange & White"

    public init() {}

    public func resolvePalette(
        source: ColorSource,
        nowPlaying: NowPlayingInfo,
        spectralColor: LEDColor,
        screenPalette: SongPalette?,
        customPalette: SongPalette,
        dt: Double
    ) -> SongPalette {
        let nextTarget: SongPalette

        switch source {
        case .auto:
            if let artPalette = nowPlaying.palette, nowPlaying.hasTrack {
                nextTarget = artPalette
                activeSourceDescription = "Song Art: \(nowPlaying.title)"
            } else {
                nextTarget = buildWarmSpectralPalette(from: spectralColor)
                activeSourceDescription = "Light Orange & White"
            }

        case .warmTheme:
            nextTarget = .defaultWarmOrange
            activeSourceDescription = "Light Orange & White"

        case .albumArt:
            if let artPalette = nowPlaying.palette {
                nextTarget = artPalette
                activeSourceDescription = nowPlaying.hasTrack ? nowPlaying.title : "Album Art"
            } else {
                nextTarget = .defaultWarmOrange
                activeSourceDescription = "Waiting for artwork"
            }

        case .audioSpectrum:
            nextTarget = buildWarmSpectralPalette(from: spectralColor)
            activeSourceDescription = "Warm Audio Spectrum"

        case .screenColors:
            if let screenPalette {
                nextTarget = screenPalette
                activeSourceDescription = "Screen Colors"
            } else {
                nextTarget = buildWarmSpectralPalette(from: spectralColor)
                activeSourceDescription = "Screen unavailable (Warm fallback)"
            }

        case .custom:
            nextTarget = customPalette
            activeSourceDescription = "Custom Palette"
        }

        targetPalette = nextTarget
        let blendSpeed = min(1.0, max(0.05, dt * 4.5))
        currentPalette = currentPalette.blended(toward: nextTarget, t: blendSpeed)
        return currentPalette
    }

    private func buildWarmSpectralPalette(from spectralColor: LEDColor) -> SongPalette {
        let (h, s, v) = spectralColor.toHSV()
        let primary = LEDColor.fromHSV(h: h, s: max(s, 0.65), v: max(v, 0.92))
        let secondary = LEDColor.fromHSV(h: h + 0.025, s: max(0.32, s * 0.58), v: 0.98)
        let accent = LEDColor(255, 248, 240) // Crisp warm white highlight
        return SongPalette(primary: primary, secondary: secondary, accent: accent)
    }
}
