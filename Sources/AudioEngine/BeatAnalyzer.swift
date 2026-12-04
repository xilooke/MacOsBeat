import Accelerate
import Foundation
import KreoCore

public struct AudioFrameMetrics: Equatable, Sendable {
    public let bands: [Double]        // 32 or 64 normalized bands (0...1), bass -> treble
    public let subBass: Double        // Kick / sub-bass energy (0...1)
    public let bass: Double           // Low-end energy (0...1)
    public let mids: Double           // Vocals / synths energy (0...1)
    public let treble: Double         // Hi-hats / air energy (0...1)
    public let overallLevel: Double   // Smoothed RMS energy (0...1)
    public let beatTriggered: Bool    // True on beat onset frame
    public let beatEnvelope: Double   // 1.0 on beat, smoothly decays to 0.0
    public let beatCount: Int         // Monotonic beat counter
    public let estimatedBPM: Double   // 0 if unknown yet
    public let isSilent: Bool
    public let spectralColor: LEDColor

    public static func silent(bandCount: Int = 64) -> AudioFrameMetrics {
        AudioFrameMetrics(
            bands: [Double](repeating: 0, count: bandCount),
            subBass: 0,
            bass: 0,
            mids: 0,
            treble: 0,
            overallLevel: 0,
            beatTriggered: false,
            beatEnvelope: 0,
            beatCount: 0,
            estimatedBPM: 0,
            isSilent: true,
            spectralColor: LEDColor(255, 168, 102)
        )
    }

    public static let silent = silent(bandCount: 64)
}

public final class BeatAnalyzer: @unchecked Sendable {
    public let fftSize: Int
    public private(set) var bandCount: Int

    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private var window: [Float]
    private var windowed = [Float]()
    private var realPart = [Float]()
    private var imagPart = [Float]()
    private var magnitudes = [Float]()
    private var sampleScratch = [Float]()

    private var prevKickSpectrum = [Float]()
    private var fluxHistory = [Double]()
    private let fluxHistoryMax = 36

    private var smoothedBands: [Double]
    private var peakTracker: Double = 0.015
    private var bandPeaks: [Double]

    private var lastBeatTime: CFAbsoluteTime = -10.0
    private var beatEnvelope: Double = 0
    private var beatCount: Int = 0
    private var beatIntervals = [Double]()
    private var estimatedBPM: Double = 0
    private var smoothedHue: Double = 0.065
    private var smoothedSat: Double = 0.68

    public init(fftSize: Int = 2048, bandCount: Int = 64) {
        let validSize = max(512, fftSize)
        let validBands = (bandCount == 32) ? 32 : 64
        self.fftSize = validSize
        self.bandCount = validBands
        self.log2n = vDSP_Length(log2(Double(validSize)))
        self.fftSetup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2))!
        self.window = [Float](repeating: 0, count: validSize)
        vDSP_hann_window(&self.window, vDSP_Length(validSize), Int32(vDSP_HANN_NORM))

        self.windowed = [Float](repeating: 0, count: validSize)
        self.realPart = [Float](repeating: 0, count: validSize / 2)
        self.imagPart = [Float](repeating: 0, count: validSize / 2)
        self.magnitudes = [Float](repeating: 0, count: validSize / 2)
        self.sampleScratch = [Float](repeating: 0, count: validSize)
        self.prevKickSpectrum = [Float](repeating: 0, count: validSize / 2)
        self.smoothedBands = [Double](repeating: 0, count: validBands)
        self.bandPeaks = [Double](repeating: 0.01, count: validBands)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    public func setBandCount(_ count: Int) {
        let clamped = (count <= 32) ? 32 : 64
        guard clamped != bandCount else { return }
        bandCount = clamped
        smoothedBands = [Double](repeating: 0, count: clamped)
        bandPeaks = [Double](repeating: 0.01, count: clamped)
    }

    public func analyze(
        from ringBuffer: AudioRingBuffer,
        sampleRate: Double,
        sensitivity: Double = 1.0,
        smoothing: Double = 0.65,
        timestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    ) -> AudioFrameMetrics {
        guard ringBuffer.readLatest(into: &sampleScratch) else {
            return .silent(bandCount: bandCount)
        }
        return analyze(
            samples: sampleScratch,
            sampleRate: sampleRate,
            sensitivity: sensitivity,
            smoothing: smoothing,
            timestamp: timestamp
        )
    }

    public func analyze(
        samples: [Float],
        sampleRate: Double,
        sensitivity: Double = 1.0,
        smoothing: Double = 0.65,
        timestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    ) -> AudioFrameMetrics {
        guard samples.count >= fftSize else { return .silent(bandCount: bandCount) }

        // Compute RMS loudness first
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(fftSize))
        let rmsDouble = Double(rms)

        if rmsDouble < 0.00035 {
            beatEnvelope *= 0.85
            for i in 0..<bandCount { smoothedBands[i] *= 0.82 }
            let summary = summarizeRegions(smoothedBands)
            return AudioFrameMetrics(
                bands: smoothedBands,
                subBass: summary.subBass,
                bass: summary.bass,
                mids: summary.mids,
                treble: summary.treble,
                overallLevel: 0,
                beatTriggered: false,
                beatEnvelope: beatEnvelope,
                beatCount: beatCount,
                estimatedBPM: estimatedBPM,
                isSilent: true,
                spectralColor: LEDColor.fromHSV(h: smoothedHue, s: 0.52, v: 0.72)
            )
        }

        // Apply Hann window and perform real-to-complex FFT
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

        let halfN = fftSize / 2
        realPart.withUnsafeMutableBufferPointer { rBuf in
            imagPart.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBufferPointer { wBuf in
                    wBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
                        vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(halfN))
            }
        }

        // Scale FFT magnitudes
        var scale = Float(1.0 / Float(fftSize))
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, vDSP_Length(halfN))

        // Map FFT bins into 32 or 64 logarithmic frequency bands (35 Hz -> 14 kHz)
        let sr = max(16000.0, sampleRate)
        let binHz = sr / Double(fftSize)
        let minHz = 35.0
        let maxHz = min(14000.0, sr * 0.45)

        var rawBands = [Double](repeating: 0, count: bandCount)
        for b in 0..<bandCount {
            let fLow = minHz * pow(maxHz / minHz, Double(b) / Double(bandCount))
            let fHigh = minHz * pow(maxHz / minHz, Double(b + 1) / Double(bandCount))
            let bandRMS: Double

            if fHigh - fLow < binHz {
                // Sub-bin interpolation so narrow low bands remain distinct and smooth
                let fCenter = sqrt(fLow * fHigh)
                let fracBin = max(1.0, min(Double(halfN - 2), fCenter / binHz))
                let lo = Int(floor(fracBin))
                let hi = min(halfN - 1, lo + 1)
                let t = fracBin - Double(lo)
                bandRMS = Double(magnitudes[lo]) * (1.0 - t) + Double(magnitudes[hi]) * t
            } else {
                let idxLow = max(1, Int(floor(fLow / binHz)))
                let idxHigh = min(halfN - 1, max(idxLow, Int(ceil(fHigh / binHz))))
                var sumSq: Double = 0
                for k in idxLow...idxHigh {
                    let m = Double(magnitudes[k])
                    sumSq += m * m
                }
                bandRMS = sqrt(sumSq / Double(idxHigh - idxLow + 1))
            }

            // Normalized perceptual tilt (consistent across 32 and 64 bands)
            let normPos = Double(b) / Double(max(1, bandCount - 1))
            let tilt = 1.0 + normPos * 3.3
            rawBands[b] = bandRMS * tilt
        }

        // Adaptive AGC per global frame + gentle per-band peak balancing
        let frameMax = rawBands.max() ?? 0.001
        peakTracker = max(frameMax, peakTracker * 0.993, 0.0025)
        let gainFactor = max(0.35, min(sensitivity, 2.5))

        let attack = 0.65
        let release = max(0.08, min(0.45, 1.0 - smoothing * 0.72))
        var normalizedBands = [Double](repeating: 0, count: bandCount)

        for b in 0..<bandCount {
            bandPeaks[b] = max(rawBands[b], bandPeaks[b] * 0.996, peakTracker * 0.25)
            let norm = min(1.0, pow((rawBands[b] / bandPeaks[b]) * gainFactor, 0.78))
            let prev = smoothedBands[b]
            let coeff = norm > prev ? attack : release
            let next = prev + (norm - prev) * coeff
            smoothedBands[b] = next
            normalizedBands[b] = next
        }

        // Spectral flux onset detection focused on kick / snare punch (30 Hz -> 260 Hz)
        let kickLow = max(1, Int(floor(30.0 / binHz)))
        let kickHigh = min(halfN - 1, max(kickLow + 1, Int(ceil(260.0 / binHz))))
        var kickFlux: Double = 0
        for k in kickLow...kickHigh {
            let diff = magnitudes[k] - prevKickSpectrum[k]
            if diff > 0 { kickFlux += Double(diff) }
        }
        for k in 0..<halfN {
            prevKickSpectrum[k] = magnitudes[k]
        }

        fluxHistory.append(kickFlux)
        if fluxHistory.count > fluxHistoryMax {
            fluxHistory.removeFirst(fluxHistory.count - fluxHistoryMax)
        }

        let meanFlux = fluxHistory.reduce(0, +) / Double(max(1, fluxHistory.count))
        let variance = fluxHistory.reduce(0) { $0 + ($1 - meanFlux) * ($1 - meanFlux) } / Double(max(1, fluxHistory.count))
        let stdFlux = sqrt(variance)

        // Higher sensitivity lowers the beat threshold multiplier
        let thresholdMultiplier = max(0.75, 2.15 - (gainFactor - 0.5) * 0.72)
        let threshold = max(meanFlux + thresholdMultiplier * stdFlux, 0.002)

        let cooldown = 0.145 // ~410 BPM max ceiling to suppress double-triggers on bass rumble
        var beatTriggered = false
        if fluxHistory.count >= 6 && kickFlux > threshold && (timestamp - lastBeatTime) >= cooldown {
            beatTriggered = true
            let dt = timestamp - lastBeatTime
            lastBeatTime = timestamp
            beatCount += 1
            beatEnvelope = 1.0

            if dt >= 0.27 && dt <= 1.5 { // 40..222 BPM range
                beatIntervals.append(dt)
                if beatIntervals.count > 12 {
                    beatIntervals.removeFirst()
                }
                if beatIntervals.count >= 3 {
                    let sorted = beatIntervals.sorted()
                    let median = sorted[sorted.count / 2]
                    estimatedBPM = (60.0 / median).rounded()
                }
            }
        } else {
            let decay = 0.78 + min(max(smoothing, 0.0), 1.0) * 0.14
            beatEnvelope *= decay
            if beatEnvelope < 0.01 { beatEnvelope = 0 }
        }

        let summary = summarizeRegions(normalizedBands)
        let overall = min(1.0, (summary.bass * 0.45 + summary.mids * 0.35 + summary.treble * 0.20))

        // Warm light-orange / apricot / crisp-white spectral color (non-neon)
        let totalWeight = summary.bass + summary.mids + summary.treble + 0.001
        let targetHue = (summary.bass * 0.055 + summary.mids * 0.082 + summary.treble * 0.095) / totalWeight
        let targetSat = min(0.82, max(0.18, (summary.bass * 0.80 + summary.mids * 0.50 + summary.treble * 0.16) / totalWeight))
        smoothedHue += (targetHue - smoothedHue) * 0.18
        smoothedSat += (targetSat - smoothedSat) * 0.18
        let spectralColor = LEDColor.fromHSV(
            h: smoothedHue,
            s: smoothedSat,
            v: min(1.0, 0.72 + overall * 0.28)
        )

        return AudioFrameMetrics(
            bands: normalizedBands,
            subBass: summary.subBass,
            bass: summary.bass,
            mids: summary.mids,
            treble: summary.treble,
            overallLevel: overall,
            beatTriggered: beatTriggered,
            beatEnvelope: beatEnvelope,
            beatCount: beatCount,
            estimatedBPM: estimatedBPM,
            isSilent: false,
            spectralColor: spectralColor
        )
    }

    private func summarizeRegions(_ bands: [Double]) -> (subBass: Double, bass: Double, mids: Double, treble: Double) {
        let n = bands.count
        guard n > 0 else { return (0, 0, 0, 0) }
        let subEnd = max(1, n / 8)
        let bassEnd = max(subEnd + 1, n / 4)
        let midEnd = max(bassEnd + 1, (n * 11) / 16)

        let subBass = bands[0..<subEnd].reduce(0, +) / Double(subEnd)
        let bass = bands[0..<bassEnd].reduce(0, +) / Double(bassEnd)
        let mids = bands[bassEnd..<midEnd].reduce(0, +) / Double(midEnd - bassEnd)
        let treble = bands[midEnd..<n].reduce(0, +) / Double(max(1, n - midEnd))
        return (subBass, bass, mids, treble)
    }
}
