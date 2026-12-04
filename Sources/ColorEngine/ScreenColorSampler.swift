import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

public enum ScreenCaptureAccessStatus: Equatable, Sendable {
    case unknown
    case granted
    case denied(String)
}

public final class ScreenColorSampler: @unchecked Sendable {
    public private(set) var accessStatus: ScreenCaptureAccessStatus = .unknown
    public private(set) var latestPalette: SongPalette?

    private var timer: Timer?
    private var isSampling = false

    public init() {
        refreshPermissionStatus()
    }

    deinit {
        stop()
    }

    public func refreshPermissionStatus() {
        if CGPreflightScreenCaptureAccess() {
            accessStatus = .granted
        } else {
            accessStatus = .denied("Screen Recording permission required for Screen Color sync.")
        }
    }

    public func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermissionStatus()
    }

    public func start() {
        refreshPermissionStatus()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in
            self?.sampleOnce()
        }
        sampleOnce()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sampleOnce() {
        guard !isSampling else { return }
        guard CGPreflightScreenCaptureAccess() else {
            accessStatus = .denied("Enable Screen Recording in System Settings for Screen Color mode.")
            return
        }
        accessStatus = .granted
        isSampling = true

        Task { [weak self] in
            defer {
                DispatchQueue.main.async {
                    self?.isSampling = false
                }
            }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first else { return }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.width = 64
                cfg.height = 36
                cfg.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                let extracted = PaletteExtractor.extract(from: image)
                DispatchQueue.main.async {
                    self?.latestPalette = extracted
                }
            } catch {
                DispatchQueue.main.async {
                    self?.accessStatus = .denied("Screen capture unavailable (\(error.localizedDescription)).")
                }
            }
        }
    }
}
