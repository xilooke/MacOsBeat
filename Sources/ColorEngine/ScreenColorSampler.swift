import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import KreoCore
import ScreenCaptureKit
import os

public enum ScreenCaptureAccessStatus: Equatable, Sendable {
    case unknown
    case granted
    case denied(String)
}

public final class ScreenColorSampler: NSObject, @unchecked Sendable, SCStreamOutput, SCStreamDelegate {
    public private(set) var accessStatus: ScreenCaptureAccessStatus = .unknown
    public private(set) var latestPalette: SongPalette?
    public private(set) var latestGrid: [LEDColor] = []

    public static let gridCols = 16
    public static let gridRows = 6

    private let log = Logger(subsystem: "com.kreo.beat", category: "screen")
    private let sampleQueue = DispatchQueue(label: "com.kreo.beat.screen", qos: .userInteractive)
    private var stream: SCStream?
    private var isStarting = false
    private var isActive = false
    private var smoothedGrid: [LEDColor] = []

    public override init() {
        super.init()
        refreshPermissionStatus()
    }

    deinit {
        stop()
    }

    public func refreshPermissionStatus() {
        if CGPreflightScreenCaptureAccess() {
            accessStatus = .granted
        } else if stream == nil {
            accessStatus = .denied("Allow Screen Recording for MacOsBeat in System Settings, then click Retry or Reopen App.")
        }
    }

    public func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermissionStatus()
        startStreamIfNeeded()
    }

    public func start() {
        isActive = true
        refreshPermissionStatus()
        startStreamIfNeeded()
    }

    public func stop() {
        isActive = false
        let currentStream = stream
        stream = nil
        isStarting = false
        if let currentStream {
            Task {
                try? await currentStream.stopCapture()
            }
        }
    }

    public func restart() {
        stop()
        isActive = true
        startStreamIfNeeded()
    }

    private func startStreamIfNeeded() {
        guard isActive, stream == nil, !isStarting else { return }
        isStarting = true

        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard self.isActive else {
                    await MainActor.run { self.isStarting = false }
                    return
                }
                guard let display = content.displays.first else {
                    await MainActor.run {
                        self.isStarting = false
                        self.accessStatus = .denied("No active display found for Screen Color sync.")
                    }
                    return
                }

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.width = 64
                cfg.height = 36
                cfg.pixelFormat = kCVPixelFormatType_32BGRA
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 15)
                cfg.queueDepth = 2
                cfg.showsCursor = false

                let newStream = SCStream(filter: filter, configuration: cfg, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.sampleQueue)
                try await newStream.startCapture()

                await MainActor.run {
                    if self.isActive {
                        self.stream = newStream
                        self.accessStatus = .granted
                    } else {
                        Task { try? await newStream.stopCapture() }
                    }
                    self.isStarting = false
                }
                self.log.notice("SCStream live screen sync started (\(display.width, privacy: .public)x\(display.height, privacy: .public))")
            } catch {
                self.log.error("SCStream start failed: \(error.localizedDescription, privacy: .public)")
                await MainActor.run {
                    self.isStarting = false
                    self.stream = nil
                    let msg: String
                    if !CGPreflightScreenCaptureAccess() {
                        msg = "Enable Screen Recording for MacOsBeat in System Settings, then click Retry or Reopen App."
                    } else {
                        msg = "Screen capture failed: \(error.localizedDescription)"
                    }
                    self.accessStatus = .denied(msg)
                }
            }
        }
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        let palette = PaletteExtractor.extract(
            fromBGRA: ptr,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow
        )
        let rawGrid = PaletteExtractor.sampleSpatialGrid(
            fromBGRA: ptr,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            gridCols: Self.gridCols,
            gridRows: Self.gridRows
        )

        if smoothedGrid.count != rawGrid.count {
            smoothedGrid = rawGrid
        } else {
            for i in rawGrid.indices {
                smoothedGrid[i] = smoothedGrid[i].blended(with: rawGrid[i], t: 0.42)
            }
        }
        let publishedGrid = smoothedGrid

        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive else { return }
            self.accessStatus = .granted
            if let palette {
                self.latestPalette = palette
            }
            if !publishedGrid.isEmpty {
                self.latestGrid = publishedGrid
            }
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        log.error("SCStream stopped with error: \(error.localizedDescription, privacy: .public)")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stream = nil
            self.isStarting = false
            if self.isActive {
                self.accessStatus = .denied("Screen capture stopped (\(error.localizedDescription)). Click Retry.")
            }
        }
    }
}
