import AudioToolbox
import CoreAudio
import Foundation

public enum AudioCaptureState: Equatable, Sendable {
    case stopped
    case running(sampleRate: Double)
    case permissionRequired(String)
    case error(String)
}

public final class SystemAudioTap: @unchecked Sendable {
    public private(set) var sampleRate: Double = 48000.0
    public private(set) var state: AudioCaptureState = .stopped {
        didSet {
            guard oldValue != state else { return }
            let next = state
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?(next)
            }
        }
    }

    public var onStateChange: ((AudioCaptureState) -> Void)?
    public let ringBuffer = AudioRingBuffer(capacity: 8192)

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var channelCount: Int = 2
    private var isNonInterleaved: Bool = false
    private var scratchMono = [Float](repeating: 0, count: 4096)
    private var isRunning = false
    private var routeListenerBlock: AudioObjectPropertyListenerBlock?

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        guard !isRunning else { return }
        if #available(macOS 14.2, *) {
            startProcessTap()
            installDefaultOutputRouteWatcher()
        } else {
            state = .error("System audio capture requires macOS 14.2 or newer.")
        }
    }

    public func stop() {
        removeDefaultOutputRouteWatcher()
        teardownTap()
        isRunning = false
        state = .stopped
    }

    @available(macOS 14.2, *)
    private func startProcessTap() {
        teardownTap()
        ringBuffer.reset()

        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tapDesc.name = "MacOsBeatSystemTap"
        tapDesc.muteBehavior = .unmuted

        var newTapID: AudioObjectID = kAudioObjectUnknown
        var err = AudioHardwareCreateProcessTap(tapDesc, &newTapID)
        guard err == noErr, newTapID != kAudioObjectUnknown else {
            state = .permissionRequired(
                "Allow System Audio Recording in Privacy & Security if prompted (err \(err))."
            )
            return
        }
        tapID = newTapID

        var uidProp = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uidRef: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        err = AudioObjectGetPropertyData(newTapID, &uidProp, 0, nil, &uidSize, &uidRef)
        guard err == noErr, let tapUID = uidRef?.takeRetainedValue() as String? else {
            teardownTap()
            state = .error("Could not query CoreAudio tap UID (\(err)).")
            return
        }

        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MacOsBeatAudioTapDevice",
            kAudioAggregateDeviceUIDKey: "com.kreo.beat.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var newAggID: AudioObjectID = kAudioObjectUnknown
        err = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard err == noErr, newAggID != kAudioObjectUnknown else {
            teardownTap()
            state = .error("Could not create aggregate audio device (\(err)).")
            return
        }
        aggregateDeviceID = newAggID

        var fmtProp = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        err = AudioObjectGetPropertyData(newAggID, &fmtProp, 0, nil, &asbdSize, &asbd)
        if err == noErr {
            sampleRate = asbd.mSampleRate > 1000 ? asbd.mSampleRate : 48000.0
            channelCount = max(1, Int(asbd.mChannelsPerFrame))
            isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        }

        var newProcID: AudioDeviceIOProcID?
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        err = AudioDeviceCreateIOProcID(newAggID, { _, _, inInputData, _, _, _, clientData in
            guard let clientData else { return noErr }
            let tap = Unmanaged<SystemAudioTap>.fromOpaque(clientData).takeUnretainedValue()
            tap.handleAudioBufferList(inInputData)
            return noErr
        }, selfPtr, &newProcID)

        guard err == noErr, let newProcID else {
            teardownTap()
            state = .error("Could not register audio IO proc (\(err)).")
            return
        }
        ioProcID = newProcID

        err = AudioDeviceStart(newAggID, newProcID)
        guard err == noErr else {
            teardownTap()
            state = .error("Could not start audio capture (\(err)).")
            return
        }

        isRunning = true
        state = .running(sampleRate: sampleRate)
    }

    private func handleAudioBufferList(_ bufferListPtr: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferListPtr))
        guard let first = abl.first, let data = first.mData, first.mDataByteSize > 0 else { return }

        let floatPtr = data.assumingMemoryBound(to: Float.self)
        let totalFloats = Int(first.mDataByteSize) / MemoryLayout<Float>.size

        if isNonInterleaved || channelCount == 1 {
            let frames = totalFloats
            if abl.count >= 2, let ch2Data = abl[1].mData {
                let ch2 = ch2Data.assumingMemoryBound(to: Float.self)
                ensureScratchCapacity(frames)
                for i in 0..<frames {
                    scratchMono[i] = 0.5 * (floatPtr[i] + ch2[i])
                }
                scratchMono.withUnsafeBufferPointer { ptr in
                    if let base = ptr.baseAddress {
                        ringBuffer.append(base, count: frames)
                    }
                }
            } else {
                ringBuffer.append(floatPtr, count: frames)
            }
        } else {
            let frames = totalFloats / channelCount
            guard frames > 0 else { return }
            ensureScratchCapacity(frames)
            let ch = channelCount
            if ch == 2 {
                for i in 0..<frames {
                    scratchMono[i] = 0.5 * (floatPtr[i * 2] + floatPtr[i * 2 + 1])
                }
            } else {
                let inv = 1.0 / Float(ch)
                for i in 0..<frames {
                    var sum: Float = 0
                    let base = i * ch
                    for c in 0..<ch { sum += floatPtr[base + c] }
                    scratchMono[i] = sum * inv
                }
            }
            scratchMono.withUnsafeBufferPointer { ptr in
                if let base = ptr.baseAddress {
                    ringBuffer.append(base, count: frames)
                }
            }
        }
    }

    private func ensureScratchCapacity(_ frames: Int) {
        if scratchMono.count < frames {
            scratchMono = [Float](repeating: 0, count: frames)
        }
    }

    private func teardownTap() {
        if aggregateDeviceID != kAudioObjectUnknown, let proc = ioProcID {
            AudioDeviceStop(aggregateDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, proc)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if #available(macOS 14.2, *), tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    private func installDefaultOutputRouteWatcher() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.isRunning else { return }
                if #available(macOS 14.2, *) {
                    self.startProcessTap()
                }
            }
        }
        routeListenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            DispatchQueue.main,
            block
        )
    }

    private func removeDefaultOutputRouteWatcher() {
        guard let block = routeListenerBlock else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            DispatchQueue.main,
            block
        )
        routeListenerBlock = nil
    }
}
