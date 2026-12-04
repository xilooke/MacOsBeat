import AppKit
import AudioEngine
import ColorEngine
import Combine
import Foundation
import KreoCore
import SwiftUI
import Visualizers

@MainActor
public final class SyncCoordinator: ObservableObject {
    @Published public var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: "kreo.syncEnabled")
            handleSyncToggle()
        }
    }

    @Published public var visualizerMode: VisualizerMode {
        didSet { UserDefaults.standard.set(visualizerMode.rawValue, forKey: "kreo.visualizerMode") }
    }

    @Published public var colorSource: ColorSource {
        didSet {
            UserDefaults.standard.set(colorSource.rawValue, forKey: "kreo.colorSource")
            updateScreenSamplerState()
        }
    }

    @Published public var protocolMode: StreamProtocolMode {
        didSet { UserDefaults.standard.set(protocolMode.rawValue, forKey: "kreo.protocolMode") }
    }

    @Published public var targetFPS: Double {
        didSet {
            UserDefaults.standard.set(targetFPS, forKey: "kreo.targetFPS")
            restartRenderTimerIfNeeded()
        }
    }

    @Published public var sensitivity: Double {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "kreo.sensitivity") }
    }

    @Published public var brightness: Double {
        didSet { UserDefaults.standard.set(brightness, forKey: "kreo.brightness") }
    }

    @Published public var smoothing: Double {
        didSet { UserDefaults.standard.set(smoothing, forKey: "kreo.smoothing") }
    }

    @Published public var customPalette: SongPalette {
        didSet {
            if let data = try? JSONEncoder().encode(customPalette) {
                UserDefaults.standard.set(data, forKey: "kreo.customPalette")
            }
        }
    }

    @Published public var restoreOnPause: Bool {
        didSet { UserDefaults.standard.set(restoreOnPause, forKey: "kreo.restoreOnPause") }
    }

    @Published public var spectrumBandCount: Int {
        didSet {
            let valid = (spectrumBandCount <= 32) ? 32 : 64
            if spectrumBandCount != valid {
                spectrumBandCount = valid
                return
            }
            UserDefaults.standard.set(valid, forKey: "kreo.spectrumBandCount")
            beatAnalyzer.setBandCount(valid)
        }
    }

    @Published public private(set) var connectionState: KeyboardConnectionState = .disconnected
    @Published public private(set) var audioState: AudioCaptureState = .stopped
    @Published public private(set) var screenAccessStatus: ScreenCaptureAccessStatus = .unknown
    @Published public private(set) var nowPlaying: NowPlayingInfo = .empty
    @Published public private(set) var artworkImage: NSImage?
    @Published public private(set) var metrics: AudioFrameMetrics = .silent
    @Published public private(set) var activePalette: SongPalette = .defaultWarmOrange
    @Published public private(set) var activeColorSourceLabel: String = "Light Orange & White"
    @Published public private(set) var currentFrame: [LEDColor] = Array(repeating: .black, count: KreoKeyMatrix.totalLEDCount)
    @Published public private(set) var hidLatencyMs: Double = 0
    @Published public private(set) var isHardwareTesting: Bool = false
    @Published public private(set) var hidErrorDetail: String?

    private let hidController = KreoHIDController()
    private let audioTap = SystemAudioTap()
    private let beatAnalyzer: BeatAnalyzer
    private let nowPlayingMonitor = NowPlayingMonitor()
    private let screenSampler = ScreenColorSampler()
    private let colorCoordinator = ColorSourceCoordinator()
    private let visualizer = VisualizerEngine()

    private var renderTimer: Timer?
    private var lastFrameTimestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var hardwareTestEndTime: CFAbsoluteTime = 0
    private var hardwareTestStartTime: CFAbsoluteTime = 0
    private var activeObserver: NSObjectProtocol?

    public init() {
        let defaults = UserDefaults.standard
        let storedBands = defaults.object(forKey: "kreo.spectrumBandCount") as? Int ?? 64
        let initialBands = (storedBands <= 32) ? 32 : 64
        self.spectrumBandCount = initialBands
        self.beatAnalyzer = BeatAnalyzer(fftSize: 2048, bandCount: initialBands)
        self.isSyncEnabled = defaults.object(forKey: "kreo.syncEnabled") as? Bool ?? true
        self.visualizerMode = VisualizerMode(rawValue: defaults.string(forKey: "kreo.visualizerMode") ?? "") ?? .beatPulseRipple
        self.colorSource = ColorSource(rawValue: defaults.string(forKey: "kreo.colorSource") ?? "") ?? .auto
        self.protocolMode = StreamProtocolMode(rawValue: defaults.string(forKey: "kreo.protocolMode") ?? "") ?? .liveInterleaved
        self.targetFPS = max(15, min(60, defaults.object(forKey: "kreo.targetFPS") as? Double ?? 36.0))
        self.sensitivity = max(0.3, min(2.4, defaults.object(forKey: "kreo.sensitivity") as? Double ?? 1.15))
        self.brightness = max(0.1, min(1.0, defaults.object(forKey: "kreo.brightness") as? Double ?? 1.0))
        self.smoothing = max(0.05, min(0.95, defaults.object(forKey: "kreo.smoothing") as? Double ?? 0.62))
        self.restoreOnPause = defaults.object(forKey: "kreo.restoreOnPause") as? Bool ?? true

        let themeVersion = defaults.integer(forKey: "kreo.themeVersion")
        if themeVersion >= 2,
           let data = defaults.data(forKey: "kreo.customPalette"),
           let decoded = try? JSONDecoder().decode(SongPalette.self, from: data) {
            self.customPalette = decoded
        } else {
            self.customPalette = .defaultWarmOrange
            defaults.set(2, forKey: "kreo.themeVersion")
        }

        setupCallbacks()
    }

    public func boot() {
        hidController.start()
        hidErrorDetail = hidController.lastError
        nowPlayingMonitor.start()
        screenSampler.refreshPermissionStatus()
        screenAccessStatus = screenSampler.accessStatus
        updateScreenSamplerState()
        if isSyncEnabled {
            audioTap.start()
            startRenderTimer()
        }

        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if !self.connectionState.isStreamable {
                        self.retryHIDConnection()
                    }
                }
            }
        }
    }

    public func shutdown() {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
        stopRenderTimer()
        audioTap.stop()
        screenSampler.stop()
        nowPlayingMonitor.stop()
        if restoreOnPause {
            hidController.restoreOriginalLighting()
        }
        hidController.stop()
    }

    public func retryHIDConnection() {
        hidController.recheckAndReconnect()
        connectionState = hidController.connectionState
        hidErrorDetail = hidController.lastError
    }

    public func requestHIDAccessAndRetry() {
        hidController.requestAccessAndReconnect()
        connectionState = hidController.connectionState
        hidErrorDetail = hidController.lastError
    }

    public func triggerHardwareTest() {
        let now = CFAbsoluteTimeGetCurrent()
        hardwareTestStartTime = now
        hardwareTestEndTime = now + 2.2
        isHardwareTesting = true
        if renderTimer == nil {
            startRenderTimer()
        }
    }

    public func requestScreenRecordingAccess() {
        screenSampler.requestPermission()
        screenAccessStatus = screenSampler.accessStatus
        updateScreenSamplerState()
    }

    public func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public func applyPresetPalette(_ palette: SongPalette) {
        customPalette = palette
        if colorSource != .custom {
            colorSource = .custom
        }
    }

    private func setupCallbacks() {
        hidController.onConnectionChange = { [weak self] state in
            self?.connectionState = state
            self?.hidErrorDetail = self?.hidController.lastError
        }
        audioTap.onStateChange = { [weak self] state in
            self?.audioState = state
        }
        nowPlayingMonitor.onUpdate = { [weak self] info, image in
            self?.nowPlaying = info
            self?.artworkImage = image
        }
    }

    private func handleSyncToggle() {
        if isSyncEnabled {
            audioTap.start()
            updateScreenSamplerState()
            startRenderTimer()
        } else {
            stopRenderTimer()
            audioTap.stop()
            screenSampler.stop()
            if restoreOnPause {
                hidController.restoreOriginalLighting()
            }
            metrics = .silent(bandCount: spectrumBandCount)
            currentFrame = Array(repeating: .black, count: KreoKeyMatrix.totalLEDCount)
        }
    }

    private func updateScreenSamplerState() {
        if isSyncEnabled && colorSource == .screenColors {
            screenSampler.start()
        } else {
            screenSampler.stop()
        }
        screenAccessStatus = screenSampler.accessStatus
    }

    private func startRenderTimer() {
        stopRenderTimer()
        lastFrameTimestamp = CFAbsoluteTimeGetCurrent()
        let interval = 1.0 / max(15.0, min(60.0, targetFPS))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickFrame()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func stopRenderTimer() {
        renderTimer?.invalidate()
        renderTimer = nil
    }

    private func restartRenderTimerIfNeeded() {
        guard renderTimer != nil else { return }
        startRenderTimer()
    }

    private func tickFrame() {
        let now = CFAbsoluteTimeGetCurrent()
        let dt = max(0.005, min(0.1, now - lastFrameTimestamp))
        lastFrameTimestamp = now

        if isHardwareTesting {
            if now < hardwareTestEndTime {
                let progress = (now - hardwareTestStartTime) / max(0.1, hardwareTestEndTime - hardwareTestStartTime)
                let frame = buildHardwareTestFrame(progress: progress)
                currentFrame = frame
                hidController.submitFrame(frame, mode: protocolMode)
                hidLatencyMs = hidController.lastWriteLatencyMs
                return
            } else {
                isHardwareTesting = false
                if !isSyncEnabled {
                    stopRenderTimer()
                    if restoreOnPause {
                        hidController.restoreOriginalLighting()
                    }
                    return
                }
            }
        }

        guard isSyncEnabled else { return }

        let nextMetrics = beatAnalyzer.analyze(
            from: audioTap.ringBuffer,
            sampleRate: audioTap.sampleRate,
            sensitivity: sensitivity,
            smoothing: smoothing,
            timestamp: now
        )
        metrics = nextMetrics

        screenAccessStatus = screenSampler.accessStatus
        let resolvedPalette = colorCoordinator.resolvePalette(
            source: colorSource,
            nowPlaying: nowPlaying,
            spectralColor: nextMetrics.spectralColor,
            screenPalette: screenSampler.latestPalette,
            customPalette: customPalette,
            dt: dt
        )
        activePalette = resolvedPalette
        activeColorSourceLabel = colorCoordinator.activeSourceDescription

        let frame = visualizer.renderFrame(
            mode: visualizerMode,
            metrics: nextMetrics,
            palette: resolvedPalette,
            brightness: brightness,
            dt: dt
        )
        currentFrame = frame

        hidController.submitFrame(frame, mode: protocolMode)
        hidLatencyMs = hidController.lastWriteLatencyMs
    }

    private func buildHardwareTestFrame(progress: Double) -> [LEDColor] {
        var frame = [LEDColor](repeating: .black, count: KreoKeyMatrix.totalLEDCount)
        let pal = SongPalette.defaultWarmOrange
        for key in KreoKeyMatrix.keys {
            let wave = 0.5 + 0.5 * sin((key.centerX * 1.4 - progress * 2.2) * .pi * 2.0)
            let c = wave < 0.5
                ? pal.primary.blended(with: pal.secondary, t: wave * 2.0)
                : pal.secondary.blended(with: pal.accent, t: (wave - 0.5) * 2.0)
            frame[key.ledIndex] = c.scaled(by: brightness)
        }
        return frame
    }
}
