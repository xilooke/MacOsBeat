import Foundation

public enum KreoProtocol {
    public static let vendorID: Int = 0x258A
    public static let productID: Int = 0x010C
    public static let usagePage: Int = 0xFF00
    public static let usage: Int = 0x01

    public static let wirelessReceiverVendorID: Int = 0x3554
    public static let wirelessReceiverProductID: Int = 0xFA09

    public static let reportID: UInt8 = 0x06
    public static let reportLength = 520
    public static let profileSize = 128
    public static let lightTableSize = 480
    public static let ledCount = KreoKeyMatrix.totalLEDCount // 126
    public static let framePayloadBytes = ledCount * 3        // 378

    // Read queries
    public static let readProfileCommand: [UInt8] = [0x84, 0x00, 0x00, 0x01, 0x00, 0x80]
    public static let readLightTableCommand: [UInt8] = [0x8A, 0x00, 0x00, 0x01, 0x00, 0xE3, 0x01]
    public static let readKeymapCommand: [UInt8] = [0x83, 0x00, 0x00, 0x01, 0x00, 0xF8, 0x01]
    public static let prepareCustomWriteCommand: [UInt8] = [0x86, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01]

    // Write headers (following report ID 0x06 or variant 0x08)
    public static let streamHeader: [UInt8] = [0x06, 0x08, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01]
    public static let variantStreamHeader: [UInt8] = [0x08, 0x0A, 0x7A, 0x01, 0x00, 0x00, 0x00]
    public static let customHeader: [UInt8] = [0x06, 0x06, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01]
    public static let profileWriteHeader: [UInt8] = [0x06, 0x04, 0x00, 0x00, 0x01, 0x00, 0x80, 0x00]

    // Default palette & mode payloads for static fallback / restore
    public static let basePaletteHeader: [UInt8] = [0x06, 0x0A, 0x00, 0x00, 0x01, 0x00, 0x00, 0x02]
    public static let staticModeID = 1
    public static let customModeID = 277

    public static func streamHeader(for kind: StreamHeaderKind) -> [UInt8] {
        switch kind {
        case .standard0608:
            return streamHeader
        case .variant080A:
            return variantStreamHeader
        }
    }

    /// Builds a real-time RAM streaming packet (`0x06 0x08` or `0x08 0x0A`) with interleaved `[R, G, B]` per LED slot.
    public static func buildLiveStreamInterleavedReport(
        frame: [LEDColor],
        streamKind: StreamHeaderKind = .standard0608,
        reportLength length: Int = reportLength
    ) -> [UInt8] {
        let header = streamHeader(for: streamKind)
        let targetLength = max(header.count + 3, length)
        var packet = [UInt8](repeating: 0, count: targetLength)
        for i in 0..<header.count {
            packet[i] = header[i]
        }
        let payloadOffset = header.count
        let maxCapacity = max(0, (targetLength - payloadOffset) / 3)
        let count = min(frame.count, min(ledCount, maxCapacity))
        for i in 0..<count {
            let base = payloadOffset + (i * 3)
            packet[base] = frame[i].r
            packet[base + 1] = frame[i].g
            packet[base + 2] = frame[i].b
        }
        return packet
    }

    /// Builds a real-time packet (`0x06 0x08` or `0x08 0x0A`) using planar `[R*N, G*N, B*N]` layout.
    public static func buildLiveStreamPlanarReport(
        frame: [LEDColor],
        streamKind: StreamHeaderKind = .standard0608,
        reportLength length: Int = reportLength
    ) -> [UInt8] {
        buildPlanarReport(header: streamHeader(for: streamKind), frame: frame, reportLength: length)
    }

    /// Builds a 520-byte `0x06 0x06` custom per-key static frame packet (planar layout).
    public static func buildCustomPlanarReport(
        frame: [LEDColor],
        reportLength length: Int = reportLength
    ) -> [UInt8] {
        buildPlanarReport(header: customHeader, frame: frame, reportLength: length)
    }

    private static func buildPlanarReport(
        header: [UInt8],
        frame: [LEDColor],
        reportLength length: Int = reportLength
    ) -> [UInt8] {
        let targetLength = max(header.count + 3, length)
        var packet = [UInt8](repeating: 0, count: targetLength)
        for i in 0..<header.count {
            packet[i] = header[i]
        }
        let payloadOffset = header.count
        let slotsPerChannel = min(ledCount, max(0, (targetLength - payloadOffset) / 3))
        let count = min(frame.count, slotsPerChannel)
        for i in 0..<count {
            packet[payloadOffset + i] = frame[i].r
            packet[payloadOffset + slotsPerChannel + i] = frame[i].g
            packet[payloadOffset + (slotsPerChannel * 2) + i] = frame[i].b
        }
        return packet
    }

    /// Builds a 520-byte `0x06 0x04` profile write report from a saved 128-byte profile blob.
    public static func buildProfileRestoreReport(profile128: [UInt8]) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportLength)
        for i in 0..<profileWriteHeader.count {
            packet[i] = profileWriteHeader[i]
        }
        let count = min(profile128.count, profileSize)
        for i in 0..<count {
            packet[8 + i] = profile128[i]
        }
        return packet
    }

    /// Builds a 520-byte `0x06 0x04` profile report modified for a specific mode ID and brightness (0..4).
    public static func buildProfileModeReport(
        baseProfile128: [UInt8],
        modeID: Int,
        brightnessLevel: UInt8? = nil
    ) -> [UInt8] {
        var profile = baseProfile128.count >= profileSize
            ? Array(baseProfile128.prefix(profileSize))
            : defaultProfile128()

        profile[9] = UInt8((modeID >> 8) & 0xFF)
        profile[10] = UInt8(modeID & 0xFF)

        if let level = brightnessLevel,
           modeID != 0,
           modeID != customModeID,
           let markerIdx = findBrightnessTableStart(in: profile) {
            let bIndex = markerIdx + (modeID * 2) - 2
            let sIndex = bIndex + 1
            if sIndex < profile.count {
                profile[bIndex] = min(level, 4)
            }
        }
        return buildProfileRestoreReport(profile128: profile)
    }

    /// Builds a 520-byte `0x06 0x0A` static palette report with a uniform RGB color.
    public static func buildStaticPaletteReport(color: LEDColor) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportLength)
        for i in 0..<basePaletteHeader.count {
            packet[i] = basePaletteHeader[i]
        }
        // Offset 29 = 8 + (1 * 21) = static mode group color
        packet[29] = color.r
        packet[30] = color.g
        packet[31] = color.b
        packet[513] = 0x5A
        packet[514] = 0xA5
        return packet
    }

    /// Builds a 520-byte `0x06 0x04` global static mode report with brightness 0..255.
    public static func buildGlobalStaticModeReport(brightness255: UInt8) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportLength)
        let baseModePrefix: [UInt8] = [
            0x06, 0x04, 0x00, 0x00, 0x01, 0x00, 0x80, 0x00,
            0x00, 0x03, 0x03, 0x01, 0x00, 0x00, 0x04, 0x04,
            0x07, 0x00, 0x01, 0x20, 0x01, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x01, 0x00, 0x04, 0x02, 0x00, 0xFF
        ]
        for i in 0..<baseModePrefix.count {
            packet[i] = baseModePrefix[i]
        }
        packet[31] = brightness255
        packet[32] = 0x06
        packet[36] = 0x01
        packet[38] = 0x04
        packet[39] = 0x02
        packet[64] = 0xFF
        packet[65] = 0xFF
        packet[134] = 0x5A
        packet[135] = 0xA5
        return packet
    }

    public static func findBrightnessTableStart(in profile128: [UInt8]) -> Int? {
        guard profile128.count >= 2 else { return nil }
        for i in 0..<(profile128.count - 1) {
            if profile128[i] == 0xFF && profile128[i + 1] == 0xFF {
                return i + 2
            }
        }
        return nil
    }

    public static func parseModeID(from profile128: [UInt8]) -> Int {
        guard profile128.count > 10 else { return staticModeID }
        let hi = Int(profile128[9])
        let lo = Int(profile128[10])
        return hi > 0 ? ((hi << 8) | lo) : (lo & 0x0F)
    }

    public static func defaultProfile128() -> [UInt8] {
        var profile = [UInt8](repeating: 0, count: profileSize)
        let prefix: [UInt8] = [
            0x00, 0x03, 0x03, 0x00, 0x00, 0x00, 0x04, 0x04,
            0x07, 0x00, 0x01, 0x20, 0x01, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x01, 0x00, 0x04, 0x02, 0x00, 0xFF,
            0x06
        ]
        for i in 0..<prefix.count { profile[i] = prefix[i] }
        profile[56] = 0xFF
        profile[57] = 0xFF
        profile[126] = 0x5A
        profile[127] = 0xA5
        return profile
    }
}
