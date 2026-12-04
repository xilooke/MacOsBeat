import Foundation
import IOKit.hid
import os

public enum KeyboardConnectionState: Equatable, Sendable {
    case disconnected
    case wirelessDongleOnly
    case permissionDenied(String)
    case connectedUSB(productName: String)

    public var isStreamable: Bool {
        if case .connectedUSB = self { return true }
        return false
    }

    public var statusText: String {
        switch self {
        case .disconnected:
            return "Compatible keyboard not detected — connect via USB-C"
        case .wirelessDongleOnly:
            return "2.4G dongle detected — connect a USB-C cable for live RGB sync"
        case .permissionDenied(let message):
            return message
        case .connectedUSB(let name):
            return "Connected via USB-C (\(name))"
        }
    }
}

public final class KreoHIDController: @unchecked Sendable {
    public var onConnectionChange: ((KeyboardConnectionState) -> Void)?

    public private(set) var connectionState: KeyboardConnectionState = .disconnected {
        didSet {
            guard oldValue != connectionState else { return }
            let state = connectionState
            DispatchQueue.main.async { [weak self] in
                self?.onConnectionChange?(state)
            }
        }
    }

    public private(set) var lastWriteLatencyMs: Double = 0
    public private(set) var lastError: String?

    private let log = Logger(subsystem: "com.kreo.beat", category: "hid")
    private let hidQueue = DispatchQueue(label: "com.kreo.beat.hid", qos: .userInteractive)
    private let frameLock = NSLock()
    private var pendingFrame: [LEDColor]?
    private var pendingProtocolMode: StreamProtocolMode = .liveInterleaved
    private var isSending = false

    private var usbManager: IOHIDManager?
    private var dongleManager: IOHIDManager?
    private var usbDevice: IOHIDDevice?
    private var donglePresent = false
    private var didRequestAccessThisSession = false
    private var permissionRetryTimer: Timer?

    private var savedProfile128: [UInt8]?
    private var preparedCustomMode = false
    private var lastStaticSendTime: CFAbsoluteTime = 0

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        stop()
        startUSBWatcher()
        startDongleWatcher()
        evaluateAccessStateIfNeeded()
    }

    public func recheckAndReconnect() {
        log.notice("recheckAndReconnect triggered")
        start()
    }

    public func requestAccessAndReconnect() {
        didRequestAccessThisSession = false
        let granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        log.notice("explicit IOHIDRequestAccess result=\(granted, privacy: .public)")
        recheckAndReconnect()
    }

    public func stop() {
        permissionRetryTimer?.invalidate()
        permissionRetryTimer = nil

        if let mgr = usbManager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            usbManager = nil
        }
        if let mgr = dongleManager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            dongleManager = nil
        }
        usbDevice = nil
        donglePresent = false
        preparedCustomMode = false
    }

    public func submitFrame(_ frame: [LEDColor], mode: StreamProtocolMode) {
        guard connectionState.isStreamable else { return }

        frameLock.lock()
        pendingFrame = frame
        pendingProtocolMode = mode
        if isSending {
            frameLock.unlock()
            return
        }
        isSending = true
        frameLock.unlock()

        hidQueue.async { [weak self] in
            self?.drainFrameQueue()
        }
    }

    public func restoreOriginalLighting() {
        guard let dev = usbDevice else { return }
        hidQueue.sync {
            preparedCustomMode = false
            if let profile = savedProfile128 {
                let report = KreoProtocol.buildProfileRestoreReport(profile128: profile)
                _ = setFeatureReport(dev, report)
            }
        }
    }

    private func evaluateAccessStateIfNeeded() {
        // If we already opened the USB device cleanly, trust the actual HID open result!
        if usbDevice != nil {
            permissionRetryTimer?.invalidate()
            permissionRetryTimer = nil
            return
        }

        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        log.notice("IOHIDCheckAccess=\(access.rawValue, privacy: .public) usbDevice=\(self.usbDevice != nil, privacy: .public)")

        if access != kIOHIDAccessTypeGranted {
            if !didRequestAccessThisSession {
                didRequestAccessThisSession = true
                _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            }
            connectionState = .permissionDenied(
                "Input Monitoring permission needed — enable MacOsBeat in System Settings, then click Retry or reopen."
            )
            schedulePermissionRetryTimer()
        } else if case .permissionDenied = connectionState {
            // Access says granted now, try re-enumerating devices
            schedulePermissionRetryTimer()
        }
    }

    private func schedulePermissionRetryTimer() {
        guard permissionRetryTimer == nil else { return }
        permissionRetryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.usbDevice != nil {
                self.permissionRetryTimer?.invalidate()
                self.permissionRetryTimer = nil
                return
            }
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
            if access == kIOHIDAccessTypeGranted {
                self.permissionRetryTimer?.invalidate()
                self.permissionRetryTimer = nil
                self.start()
            }
        }
    }

    private func drainFrameQueue() {
        while true {
            frameLock.lock()
            guard let frame = pendingFrame else {
                isSending = false
                frameLock.unlock()
                return
            }
            let mode = pendingProtocolMode
            pendingFrame = nil
            frameLock.unlock()

            guard let dev = usbDevice else { continue }
            let start = CFAbsoluteTimeGetCurrent()
            sendFrameSync(dev: dev, frame: frame, mode: mode)
            lastWriteLatencyMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        }
    }

    private func sendFrameSync(dev: IOHIDDevice, frame: [LEDColor], mode: StreamProtocolMode) {
        switch mode {
        case .liveInterleaved:
            preparedCustomMode = false
            let pkt = KreoProtocol.buildLiveStreamInterleavedReport(frame: frame)
            _ = setFeatureReport(dev, pkt)

        case .livePlanar:
            preparedCustomMode = false
            let pkt = KreoProtocol.buildLiveStreamPlanarReport(frame: frame)
            _ = setFeatureReport(dev, pkt)

        case .customPlanar:
            if !preparedCustomMode {
                let base = savedProfile128 ?? KreoProtocol.defaultProfile128()
                if KreoProtocol.parseModeID(from: base) != KreoProtocol.customModeID {
                    let modeReport = KreoProtocol.buildProfileModeReport(
                        baseProfile128: base,
                        modeID: KreoProtocol.customModeID
                    )
                    _ = setFeatureReport(dev, modeReport)
                    usleep(12_000)
                }
                _ = exchangeCommand(dev, command: KreoProtocol.prepareCustomWriteCommand)
                preparedCustomMode = true
            }
            let pkt = KreoProtocol.buildCustomPlanarReport(frame: frame)
            _ = setFeatureReport(dev, pkt)

        case .globalStatic:
            preparedCustomMode = false
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastStaticSendTime >= 0.08 else { return }
            lastStaticSendTime = now
            let avg = averageFrameColor(frame)
            let pal = KreoProtocol.buildStaticPaletteReport(color: avg.color)
            _ = setFeatureReport(dev, pal)
            usleep(6_000)
            let modeReport = KreoProtocol.buildGlobalStaticModeReport(brightness255: avg.brightness255)
            _ = setFeatureReport(dev, modeReport)
        }
    }

    private func averageFrameColor(_ frame: [LEDColor]) -> (color: LEDColor, brightness255: UInt8) {
        let active = frame.filter { $0.r > 0 || $0.g > 0 || $0.b > 0 }
        guard !active.isEmpty else { return (.black, 0) }
        var sumR = 0.0, sumG = 0.0, sumB = 0.0, maxLum = 0.0
        for c in active {
            sumR += c.rf
            sumG += c.gf
            sumB += c.bf
            maxLum = max(maxLum, max(c.rf, max(c.gf, c.bf)))
        }
        let n = Double(active.count)
        let avg = LEDColor(red: sumR / n, green: sumG / n, blue: sumB / n)
        let norm = max(avg.rf, max(avg.gf, avg.bf))
        let normalized = norm > 0.01 ? avg.scaled(by: 1.0 / norm) : avg
        let brightness = UInt8((min(max(maxLum, 0.05), 1.0) * 255.0).rounded())
        return (normalized, brightness)
    }

    private func startUSBWatcher() {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: KreoProtocol.vendorID,
            kIOHIDProductIDKey: KreoProtocol.productID,
            kIOHIDDeviceUsagePageKey: KreoProtocol.usagePage,
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<KreoHIDController>.fromOpaque(ctx).takeUnretainedValue().handleUSBAttach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<KreoHIDController>.fromOpaque(ctx).takeUnretainedValue().handleUSBRemove(dev)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let rc = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        log.notice("IOHIDManagerOpen rc=\(String(format: "0x%08x", rc), privacy: .public)")

        if rc == kIOReturnSuccess {
            // Also synchronously inspect already-attached devices in case callback timing lags
            if let devices = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>,
               let firstDev = devices.first,
               usbDevice == nil {
                handleUSBAttach(firstDev)
            }
        } else {
            lastError = String(format: "HID manager open failed (0x%08x)", rc)
            if rc == kIOReturnNotPermitted {
                connectionState = .permissionDenied(
                    "macOS blocked HID access (0xe00002e2). If already enabled, remove (-) and re-add MacOsBeat in Input Monitoring."
                )
            }
        }
        usbManager = mgr
    }

    private func startDongleWatcher() {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: KreoProtocol.wirelessReceiverVendorID,
            kIOHIDProductIDKey: KreoProtocol.wirelessReceiverProductID,
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, _ in
            guard let ctx else { return }
            let controller = Unmanaged<KreoHIDController>.fromOpaque(ctx).takeUnretainedValue()
            controller.donglePresent = true
            if controller.usbDevice == nil, case .disconnected = controller.connectionState {
                controller.connectionState = .wirelessDongleOnly
            }
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, _ in
            guard let ctx else { return }
            let controller = Unmanaged<KreoHIDController>.fromOpaque(ctx).takeUnretainedValue()
            controller.donglePresent = false
            if controller.usbDevice == nil, case .wirelessDongleOnly = controller.connectionState {
                controller.connectionState = .disconnected
            }
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        _ = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        dongleManager = mgr
    }

    private func handleUSBAttach(_ dev: IOHIDDevice) {
        let product = (IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String) ?? "Kreo Swarm"
        let rc = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        log.notice("IOHIDDeviceOpen(\(product, privacy: .public)) rc=\(String(format: "0x%08x", rc), privacy: .public)")

        guard rc == kIOReturnSuccess else {
            lastError = String(format: "Failed to open %@ (0x%08x)", product, rc)
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
            if access == kIOHIDAccessTypeGranted {
                connectionState = .permissionDenied(
                    "Input Monitoring appears enabled, but macOS returned 0x\(String(format: "%08x", rc)). Remove (-) and re-add MacOsBeat in Input Monitoring, then reopen."
                )
            } else {
                connectionState = .permissionDenied(
                    "Allow MacOsBeat in System Settings > Privacy & Security > Input Monitoring, then click Retry."
                )
            }
            schedulePermissionRetryTimer()
            return
        }

        usbDevice = dev
        preparedCustomMode = false
        lastError = nil
        permissionRetryTimer?.invalidate()
        permissionRetryTimer = nil

        hidQueue.async { [weak self] in
            guard let self else { return }
            if let rx = self.exchangeCommand(dev, command: KreoProtocol.readProfileCommand),
               rx.count >= 8 + KreoProtocol.profileSize {
                self.savedProfile128 = Array(rx[8..<(8 + KreoProtocol.profileSize)])
            }
        }

        connectionState = .connectedUSB(productName: product)
    }

    private func handleUSBRemove(_ dev: IOHIDDevice) {
        guard usbDevice == dev else { return }
        usbDevice = nil
        preparedCustomMode = false
        connectionState = donglePresent ? .wirelessDongleOnly : .disconnected
    }

    @discardableResult
    private func setFeatureReport(_ dev: IOHIDDevice, _ report: [UInt8]) -> Bool {
        let rc = report.withUnsafeBufferPointer { buf in
            IOHIDDeviceSetReport(
                dev,
                kIOHIDReportTypeFeature,
                CFIndex(report[0]),
                buf.baseAddress!,
                buf.count
            )
        }
        if rc != kIOReturnSuccess {
            lastError = String(format: "IOHIDDeviceSetReport failed: 0x%08x", rc)
            return false
        }
        return true
    }

    private func exchangeCommand(_ dev: IOHIDDevice, command: [UInt8]) -> [UInt8]? {
        var tx = [UInt8](repeating: 0, count: KreoProtocol.reportLength)
        tx[0] = KreoProtocol.reportID
        for (idx, b) in command.enumerated() where idx + 1 < tx.count {
            tx[idx + 1] = b
        }
        guard setFeatureReport(dev, tx) else { return nil }
        var rx = [UInt8](repeating: 0, count: KreoProtocol.reportLength)
        var len: CFIndex = KreoProtocol.reportLength
        let rc = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(KreoProtocol.reportID), &rx, &len)
        guard rc == kIOReturnSuccess else { return nil }
        return Array(rx.prefix(Int(len)))
    }
}
