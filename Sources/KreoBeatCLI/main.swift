import AudioEngine
import ColorEngine
import Foundation
import KreoCore
import Visualizers

@main
struct KreoBeatCLI {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--help") || args.contains("-h") {
            print("""
            macos-beat-cli — Live Beat & Song Color RGB Sync for compatible keyboards (USB-C)

            Usage:
              macos-beat-cli [options]

            Options:
              --mode <name>       Visualizer mode: beat_pulse_ripple | spectrum_bars | song_aura_flash | screen_ambilight | tri_zone | beat_wave | beat_drops
              --color <source>    Color source: auto | album_art | audio_spectrum | screen_colors | custom
              --protocol <proto>  HID protocol: live_interleaved | live_planar | custom_planar | global_static
              --bands <32|64>     Spectrum analyzer bands: 32 or 64 (default: 64)
              --fps <n>           Refresh rate 15..60 (default: 36)
              --brightness <0..1> Brightness scalar 0.1..1.0 (default: 1.0)
              --sensitivity <n>   Beat sensitivity 0.4..2.4 (default: 1.15)
              --test              Run a 2-second rainbow test on the keyboard and exit
              --probe             Print detected hardware, audio tap, and now-playing palette
            """)
            return
        }

        func argValue(_ flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        let mode = VisualizerMode(rawValue: argValue("--mode") ?? "") ?? .beatPulseRipple
        let colorSource = ColorSource(rawValue: argValue("--color") ?? "") ?? .auto
        let proto = StreamProtocolMode(rawValue: argValue("--protocol") ?? "") ?? .liveInterleaved
        let bandCount = (Int(argValue("--bands") ?? "") ?? 64) <= 32 ? 32 : 64
        let fps = max(15.0, min(60.0, Double(argValue("--fps") ?? "") ?? 36.0))
        let brightness = max(0.1, min(1.0, Double(argValue("--brightness") ?? "") ?? 1.0))
        let sensitivity = max(0.4, min(2.4, Double(argValue("--sensitivity") ?? "") ?? 1.15))
        let runTestOnly = args.contains("--test")
        let runProbeOnly = args.contains("--probe")

        let hid = KreoHIDController()
        let audioTap = SystemAudioTap()
        let analyzer = BeatAnalyzer(fftSize: 2048, bandCount: bandCount)
        let nowPlaying = NowPlayingMonitor()
        let screenSampler = ScreenColorSampler()
        let colorCoord = ColorSourceCoordinator()
        let visualizer = VisualizerEngine()
        let needsScreen = (colorSource == .screenColors || mode == .screenAmbilight)
        if needsScreen && !runTestOnly && !runProbeOnly {
            screenSampler.start()
        }

        hid.onConnectionChange = { state in
            print("[HID]", state.statusText)
        }
        hid.start()

        if runProbeOnly {
            audioTap.start()
            nowPlaying.start()
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            if let dev = hid.connectedDeviceInfo {
                print("[Device]", "\(dev.displayTitle) (\(dev.vidPidLabel)) layout=\(hid.detectedLayout.name) protocol=\(dev.streamKind)")
            }
            print("[SupportedCount]", SupportedKeyboards.catalog.count)
            print("[Audio]", audioTap.state)
            let np = nowPlaying.currentInfo
            print("[NowPlaying]", np.hasTrack ? "\(np.title) - \(np.artist) (playing=\(np.isPlaying))" : "none")
            if let pal = np.palette {
                print("[ArtworkPalette]", pal.primary.hexString, pal.secondary.hexString, pal.accent.hexString)
            } else {
                print("[ArtworkPalette] none")
            }
            audioTap.stop()
            nowPlaying.stop()
            hid.stop()
            return
        }

        if runTestOnly {
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            guard hid.connectionState.isStreamable else {
                print("Error:", hid.connectionState.statusText)
                exit(1)
            }
            print("Running 2s rainbow test via \(proto.displayName)...")
            let layout = hid.detectedLayout
            let steps = 50
            for step in 0..<steps {
                let p = Double(step) / Double(steps)
                var frame = [LEDColor](repeating: .black, count: KreoKeyMatrix.totalLEDCount)
                for key in layout.keys {
                    let hue = (key.normalizedX(widthUnits: layout.widthUnits) * 0.7 + p * 1.5).truncatingRemainder(dividingBy: 1.0)
                    if key.ledIndex >= 0 && key.ledIndex < frame.count {
                        frame[key.ledIndex] = LEDColor.fromHSV(h: hue, s: 1.0, v: brightness)
                    }
                }
                hid.submitFrame(frame, mode: proto)
                Thread.sleep(forTimeInterval: 0.04)
            }
            hid.restoreOriginalLighting()
            hid.stop()
            print("Done. Restored previous hardware lighting.")
            return
        }

        audioTap.start()
        nowPlaying.start()

        signal(SIGINT, SIG_IGN)
        let sigSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigSrc.setEventHandler {
            print("\nRestoring keyboard lighting and exiting...")
            audioTap.stop()
            screenSampler.stop()
            nowPlaying.stop()
            hid.restoreOriginalLighting()
            hid.stop()
            exit(0)
        }
        sigSrc.resume()

        var lastTime = CFAbsoluteTimeGetCurrent()
        var printCounter = 0
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / fps, repeats: true) { _ in
            let now = CFAbsoluteTimeGetCurrent()
            let dt = max(0.005, min(0.1, now - lastTime))
            lastTime = now

            let metrics = analyzer.analyze(
                from: audioTap.ringBuffer,
                sampleRate: audioTap.sampleRate,
                sensitivity: sensitivity,
                smoothing: 0.62,
                timestamp: now
            )
            let palette = colorCoord.resolvePalette(
                source: (mode == .screenAmbilight && colorSource == .auto) ? .screenColors : colorSource,
                nowPlaying: nowPlaying.currentInfo,
                spectralColor: metrics.spectralColor,
                screenPalette: screenSampler.latestPalette,
                customPalette: .defaultWarmOrange,
                dt: dt
            )
            let activeGrid = (needsScreen && !screenSampler.latestGrid.isEmpty) ? screenSampler.latestGrid : nil
            let frame = visualizer.renderFrame(
                mode: mode,
                metrics: metrics,
                palette: palette,
                brightness: brightness,
                dt: dt,
                layout: hid.detectedLayout,
                screenGrid: activeGrid
            )
            hid.submitFrame(frame, mode: proto)

            printCounter += 1
            if printCounter % Int(fps) == 0 {
                let song = nowPlaying.currentInfo.hasTrack
                    ? "\(nowPlaying.currentInfo.title) - \(nowPlaying.currentInfo.artist)"
                    : "System Audio"
                print(String(
                    format: "[%@] level=%.2f beat=%d bpm=%.0f palette=(%@,%@) hid=%.1fms",
                    song,
                    metrics.overallLevel,
                    metrics.beatCount,
                    metrics.estimatedBPM,
                    palette.primary.hexString,
                    palette.accent.hexString,
                    hid.lastWriteLatencyMs
                ))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.run()
    }
}
