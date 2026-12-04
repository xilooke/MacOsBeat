import XCTest
@testable import AudioEngine
@testable import ColorEngine
@testable import KreoCore
@testable import Visualizers

final class KreoBeatTests: XCTestCase {
    func testKeyMatrixHas83UniqueKeysAndKnobInValidBounds() {
        let keys = KreoKeyMatrix.keys
        XCTAssertEqual(keys.count, 83) // 82 keys + 1 rotary knob
        let indices = Set(keys.map(\.ledIndex))
        XCTAssertEqual(indices.count, 83)
        for key in keys {
            XCTAssertGreaterThanOrEqual(key.ledIndex, 0)
            XCTAssertLessThan(key.ledIndex, KreoKeyMatrix.totalLEDCount)
            XCTAssertGreaterThanOrEqual(key.centerX, 0.0)
            XCTAssertLessThanOrEqual(key.centerX, 1.0)
            XCTAssertGreaterThanOrEqual(key.centerY, 0.0)
            XCTAssertLessThanOrEqual(key.centerY, 1.0)
        }
        XCTAssertEqual(KreoKeyMatrix.keyByLEDIndex[0]?.id, "ESC")
        XCTAssertEqual(KreoKeyMatrix.keyByLEDIndex[35]?.id, "SPACE")
        XCTAssertEqual(KreoKeyMatrix.keyByLEDIndex[90]?.isKnob, true)
    }

    func testLiveStreamInterleavedReportFormat() {
        var frame = [LEDColor](repeating: .black, count: KreoKeyMatrix.totalLEDCount)
        frame[0] = LEDColor(10, 20, 30)
        frame[35] = LEDColor(255, 128, 64)

        let packet = KreoProtocol.buildLiveStreamInterleavedReport(frame: frame)
        XCTAssertEqual(packet.count, 520)
        XCTAssertEqual(Array(packet[0..<8]), [0x06, 0x08, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01])
        XCTAssertEqual(packet[8], 10)
        XCTAssertEqual(packet[9], 20)
        XCTAssertEqual(packet[10], 30)
        let spaceBase = 8 + 35 * 3
        XCTAssertEqual(packet[spaceBase], 255)
        XCTAssertEqual(packet[spaceBase + 1], 128)
        XCTAssertEqual(packet[spaceBase + 2], 64)
    }

    func testPlanarCustomReportFormat() {
        var frame = [LEDColor](repeating: .black, count: KreoKeyMatrix.totalLEDCount)
        frame[12] = LEDColor(11, 22, 33)

        let packet = KreoProtocol.buildCustomPlanarReport(frame: frame)
        XCTAssertEqual(packet.count, 520)
        XCTAssertEqual(Array(packet[0..<8]), [0x06, 0x06, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01])
        XCTAssertEqual(packet[8 + 12], 11)
        XCTAssertEqual(packet[8 + 126 + 12], 22)
        XCTAssertEqual(packet[8 + 252 + 12], 33)
    }

    func testProfileModeParsingAndRestore() {
        let def = KreoProtocol.defaultProfile128()
        XCTAssertEqual(KreoProtocol.parseModeID(from: def), 1)
        let customReport = KreoProtocol.buildProfileModeReport(
            baseProfile128: def,
            modeID: KreoProtocol.customModeID
        )
        XCTAssertEqual(customReport.count, 520)
        XCTAssertEqual(customReport[0], 0x06)
        XCTAssertEqual(customReport[1], 0x04)
        let innerProfile = Array(customReport[8..<(8 + 128)])
        XCTAssertEqual(KreoProtocol.parseModeID(from: innerProfile), 277)
    }

    func testBeatAnalyzerDetectsKickOnsetAndSilenceWith64And32Bands() {
        let analyzer = BeatAnalyzer(fftSize: 2048, bandCount: 64)
        let sr = 48000.0
        let silence = [Float](repeating: 0, count: 2048)
        let silentMetrics = analyzer.analyze(samples: silence, sampleRate: sr, timestamp: 1.0)
        XCTAssertTrue(silentMetrics.isSilent)
        XCTAssertFalse(silentMetrics.beatTriggered)
        XCTAssertEqual(silentMetrics.bands.count, 64)

        // Warm up flux history with low-level hum
        let quiet = (0..<2048).map { i -> Float in
            0.01 * sinf(Float(2.0 * Double.pi * 440.0 * Double(i) / sr))
        }
        for step in 0..<10 {
            _ = analyzer.analyze(samples: quiet, sampleRate: sr, timestamp: 1.1 + Double(step) * 0.03)
        }

        // Sudden 75 Hz kick impulse burst
        let kick = (0..<2048).map { i -> Float in
            0.85 * sinf(Float(2.0 * Double.pi * 75.0 * Double(i) / sr))
        }
        let hitMetrics = analyzer.analyze(samples: kick, sampleRate: sr, sensitivity: 1.2, timestamp: 1.5)
        XCTAssertFalse(hitMetrics.isSilent)
        XCTAssertTrue(hitMetrics.beatTriggered)
        XCTAssertEqual(hitMetrics.beatEnvelope, 1.0, accuracy: 0.001)
        XCTAssertEqual(hitMetrics.bands.count, 64)
        XCTAssertGreaterThan(hitMetrics.subBass, 0.3)

        // Switching dynamically to 32 bands updates output count cleanly
        analyzer.setBandCount(32)
        let thirtyTwoMetrics = analyzer.analyze(samples: kick, sampleRate: sr, sensitivity: 1.2, timestamp: 1.7)
        XCTAssertEqual(thirtyTwoMetrics.bands.count, 32)
    }

    func testPaletteExtractorPicksVibrantDominantColorsOverBlack() {
        let count = 32 * 32
        var rgba = [UInt8](repeating: 0, count: count * 4)
        for i in 0..<count {
            let base = i * 4
            if i < 400 {
                // Dark border should not dominate
                rgba[base] = 8; rgba[base + 1] = 8; rgba[base + 2] = 10; rgba[base + 3] = 255
            } else if i < 750 {
                // Vivid magenta-pink
                rgba[base] = 240; rgba[base + 1] = 30; rgba[base + 2] = 160; rgba[base + 3] = 255
            } else {
                // Vivid cyan
                rgba[base] = 20; rgba[base + 1] = 220; rgba[base + 2] = 250; rgba[base + 3] = 255
            }
        }
        let palette = PaletteExtractor.extract(fromRGBA: rgba, pixelCount: count)
        XCTAssertNotNil(palette)
        if let palette {
            XCTAssertGreaterThan(max(palette.primary.r, palette.primary.g, palette.primary.b), 120)
            XCTAssertNotEqual(palette.primary, palette.secondary)
        }
    }

    func testAllVisualizerModesProduceFullFramesAndSpectrumUsesAll64Bands() {
        let engine = VisualizerEngine()
        let bands64 = (0..<64).map { i in max(0.15, 1.0 - Double(i) * 0.012) }
        let activeMetrics = AudioFrameMetrics(
            bands: bands64,
            subBass: 0.9,
            bass: 0.85,
            mids: 0.65,
            treble: 0.55,
            overallLevel: 0.78,
            beatTriggered: true,
            beatEnvelope: 1.0,
            beatCount: 1,
            estimatedBPM: 124,
            isSilent: false,
            spectralColor: LEDColor(255, 60, 140)
        )
        for mode in VisualizerMode.allCases {
            let frame = engine.renderFrame(
                mode: mode,
                metrics: activeMetrics,
                palette: .defaultWarmOrange,
                brightness: 1.0,
                dt: 1.0 / 36.0
            )
            XCTAssertEqual(frame.count, KreoKeyMatrix.totalLEDCount)
            let litKeys = frame.filter { $0.r > 0 || $0.g > 0 || $0.b > 0 }.count
            XCTAssertGreaterThan(litKeys, 10, "Mode \(mode) should light keys during active beat")
        }

        // Verify upper bands (col 15 -> bands 60..<64) drive column 15 on keyboard
        var highOnly = [Double](repeating: 0.0, count: 64)
        for i in 60..<64 { highOnly[i] = 1.0 }
        let highMetrics = AudioFrameMetrics(
            bands: highOnly,
            subBass: 0,
            bass: 0,
            mids: 0,
            treble: 1.0,
            overallLevel: 0.4,
            beatTriggered: false,
            beatEnvelope: 0,
            beatCount: 0,
            estimatedBPM: 0,
            isSilent: false,
            spectralColor: LEDColor(0, 200, 255)
        )
        let specFrame = engine.renderFrame(
            mode: .spectrumBars,
            metrics: highMetrics,
            palette: .defaultWarmOrange,
            brightness: 1.0,
            dt: 1.0 / 36.0
        )
        // Rightmost column top key (Knob ledIndex 90, row 0 col 15) should be brightly lit, while ESC (0,0) is dim floor
        let escLum = max(specFrame[0].r, specFrame[0].g, specFrame[0].b)
        let col15TopLum = max(specFrame[90].r, specFrame[90].g, specFrame[90].b)
        XCTAssertGreaterThan(col15TopLum, escLum)
    }
}
