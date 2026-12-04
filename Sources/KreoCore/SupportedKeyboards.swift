import Foundation

public enum KeyboardLayoutPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "auto"
    case swarm75 = "swarm_75"
    case compact68 = "compact_68"
    case tkl87 = "tkl_87"
    case compact99 = "compact_99"
    case full104 = "full_104"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto-Detect Layout"
        case .swarm75: return "75% (Kreo Swarm / Aula F75 / RK R75 / Hi75)"
        case .compact68: return "65% / 68-Key (Hydra 10 / Gas67 / M71 / WL68)"
        case .tkl87: return "TKL 87% (Aula F87 / Tester84 / Monka A87)"
        case .compact99: return "96% / 99-Key (Aula F99 / MCHOSE K99 / RK R98)"
        case .full104: return "Full 100% (104-Key / DK100)"
        }
    }
}

public struct SupportedKeyboardEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let brand: String
    public let model: String
    public let vendorID: Int
    public let productID: Int
    public let defaultLayout: KeyboardLayoutPreset
    public let streamKind: StreamHeaderKind

    public init(
        brand: String,
        model: String,
        vendorID: Int,
        productID: Int,
        defaultLayout: KeyboardLayoutPreset,
        streamKind: StreamHeaderKind = .standard0608
    ) {
        self.id = "\(brand)-\(model)-\(String(format: "%04x-%04x", vendorID, productID))"
        self.brand = brand
        self.model = model
        self.vendorID = vendorID
        self.productID = productID
        self.defaultLayout = defaultLayout
        self.streamKind = streamKind
    }

    public var vidPidLabel: String {
        String(format: "0x%04X:0x%04X", vendorID, productID)
    }
}

public enum StreamHeaderKind: String, Codable, Sendable {
    case standard0608 // [0x06, 0x08, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01]
    case variant080A  // [0x08, 0x0A, 0x7A, 0x01, 0x00, 0x00, 0x00]
}

public struct KeyboardLayout: Equatable, Sendable {
    public let name: String
    public let keys: [KeyDefinition]
    public let cols: Int
    public let rows: Int
    public let widthUnits: Double

    public init(name: String, keys: [KeyDefinition], cols: Int, rows: Int, widthUnits: Double) {
        self.name = name
        self.keys = keys
        self.cols = max(1, cols)
        self.rows = max(1, rows)
        self.widthUnits = max(1.0, widthUnits)
    }
}

public enum SupportedKeyboards {
    public static let catalog: [SupportedKeyboardEntry] = [
        // Kreo
        SupportedKeyboardEntry(brand: "Kreo", model: "Swarm / Swarm 75", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),

        // AULA
        SupportedKeyboardEntry(brand: "AULA", model: "F75", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "AULA", model: "F87 / F87 Pro", vendorID: 0x258A, productID: 0x010C, defaultLayout: .tkl87),
        SupportedKeyboardEntry(brand: "AULA", model: "F99 / F99 Pro", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact99),

        // MCHOSE
        SupportedKeyboardEntry(brand: "MCHOSE", model: "X75 / G75", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "MCHOSE", model: "K99 / G98", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact99),

        // LEOBOG
        SupportedKeyboardEntry(brand: "LEOBOG", model: "Hi75 / K81", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),

        // XINMENG
        SupportedKeyboardEntry(brand: "XINMENG", model: "X75", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "XINMENG", model: "M71", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact68),

        // Portronics / CIY / Terport / Ajazz OEM (0x258A:0x010C)
        SupportedKeyboardEntry(brand: "Portronics", model: "Hydra 10", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact68),
        SupportedKeyboardEntry(brand: "CIY", model: "Gas67", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact68),
        SupportedKeyboardEntry(brand: "CIY", model: "Tester84", vendorID: 0x258A, productID: 0x010C, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Terport", model: "TR9N", vendorID: 0x258A, productID: 0x010C, defaultLayout: .compact99),

        // Royal Kludge (BY Tech / SinoWealth 0xFF00)
        SupportedKeyboardEntry(brand: "Royal Kludge", model: "RK R75", vendorID: 0x258A, productID: 0x0151, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Royal Kludge", model: "RK R75 (Alt)", vendorID: 0x258A, productID: 0x015B, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Royal Kludge", model: "RK H81", vendorID: 0x258A, productID: 0x0102, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Royal Kludge", model: "RK R98", vendorID: 0x258A, productID: 0x0143, defaultLayout: .compact99),
        SupportedKeyboardEntry(brand: "Royal Kludge", model: "RK G68", vendorID: 0x258A, productID: 0x0049, defaultLayout: .compact68, streamKind: .variant080A),

        // Kzzi
        SupportedKeyboardEntry(brand: "Kzzi", model: "K75 / K75 Pro", vendorID: 0x258A, productID: 0x0112, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Kzzi", model: "K75 Pro (Alt)", vendorID: 0x258A, productID: 0x0149, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "Kzzi", model: "K75 Lite", vendorID: 0x258A, productID: 0x01B0, defaultLayout: .swarm75),

        // TOGAR / WL68 / DK / Machenike / ThundeRobot / ColorReco / Monka
        SupportedKeyboardEntry(brand: "TOGAR", model: "T9", vendorID: 0x258A, productID: 0x013D, defaultLayout: .swarm75),
        SupportedKeyboardEntry(brand: "WL68", model: "WL68", vendorID: 0x258A, productID: 0x0049, defaultLayout: .compact68),
        SupportedKeyboardEntry(brand: "DK / Machenike", model: "DK68 / DK75 / K500 / KL3089", vendorID: 0x258A, productID: 0x0049, defaultLayout: .compact68, streamKind: .variant080A),
        SupportedKeyboardEntry(brand: "ColorReco / ForgeAnt", model: "C068 / G68", vendorID: 0x258A, productID: 0x0124, defaultLayout: .compact68, streamKind: .variant080A),
        SupportedKeyboardEntry(brand: "Monka / DK", model: "A87 / DK100 (0xFF00)", vendorID: 0x05AC, productID: 0x024F, defaultLayout: .tkl87),
    ]

    public static let supportedProductIDs258A: Set<Int> = Set(
        catalog.filter { $0.vendorID == 0x258A }.map(\.productID)
    )

    public static func isSupportedHIDDevice(
        vendorID: Int,
        productID: Int,
        usagePage: Int,
        productName: String,
        maxFeatureReportSize: Int
    ) -> Bool {
        guard usagePage == KreoProtocol.usagePage, maxFeatureReportSize >= 300 else {
            return false
        }
        if vendorID == KreoProtocol.vendorID {
            // Any 0x258A vendor 0xFF00 keyboard with >= 300 byte feature reports uses the BY Tech / SinoWealth RGB frame protocol
            return true
        }
        if vendorID == 0x05AC && productID == 0x024F {
            // Only match SinoWealth/Monka/DK boards spoofing 0x05AC:0x024F (real Apple keyboards never expose 0xFF00 >= 300B)
            let lower = productName.lowercased()
            return !lower.contains("apple")
        }
        return false
    }

    public static func inferPreset(productName: String, vendorID: Int, productID: Int) -> KeyboardLayoutPreset {
        let lower = productName.lowercased()
        if lower.contains("swarm") || lower.contains("f75") || lower.contains("hi75") || lower.contains("k75") || lower.contains("r75") || lower.contains("x75") || lower.contains("h81") || lower.contains("k81") {
            return .swarm75
        }
        if lower.contains("f99") || lower.contains("k99") || lower.contains("g98") || lower.contains("r98") || lower.contains("tr9n") {
            return .compact99
        }
        if lower.contains("f87") || lower.contains("tkl") || lower.contains("87") || lower.contains("84") {
            return .tkl87
        }
        if lower.contains("104") || lower.contains("108") || lower.contains("dk100") {
            return .full104
        }
        if lower.contains("68") || lower.contains("67") || lower.contains("71") || lower.contains("hydra") {
            return .compact68
        }
        if let match = catalog.first(where: { $0.vendorID == vendorID && $0.productID == productID }) {
            return match.defaultLayout
        }
        return .swarm75
    }

    public static func layout(for preset: KeyboardLayoutPreset) -> KeyboardLayout {
        switch preset {
        case .auto, .swarm75:
            return KreoKeyMatrix.swarm75Layout
        case .compact68:
            return KreoKeyMatrix.compact68Layout
        case .tkl87:
            return KreoKeyMatrix.tkl87Layout
        case .compact99:
            return KreoKeyMatrix.compact99Layout
        case .full104:
            return KreoKeyMatrix.full104Layout
        }
    }

    /// Dynamically discovers key matrix positions from a device's `0x06 0x83` keymap response.
    public static func layoutFromKeymapResponse(_ response: [UInt8], deviceName: String) -> KeyboardLayout? {
        guard response.count >= 8 + 126 * 4 else { return nil }
        var keys: [KeyDefinition] = []
        var maxCol = 0

        for slot in 0..<KreoKeyMatrix.totalLEDCount {
            let o = 8 + slot * 4
            let raw = (UInt32(response[o]) << 24)
                | (UInt32(response[o + 1]) << 16)
                | (UInt32(response[o + 2]) << 8)
                | UInt32(response[o + 3])
            guard raw != 0 else { continue }

            let row = slot % 6
            let col = slot / 6
            maxCol = max(maxCol, col)

            // Match physical Kreo Swarm geometry when slot matches, or construct uniform grid placement
            if let known = KreoKeyMatrix.keyByLEDIndex[slot], col <= 15 {
                keys.append(known)
            } else {
                let (keyID, label, width) = labelAndWidth(forRawKeyValue: raw, slot: slot)
                let isKnob = (raw == 0x020000E2 && row == 0)
                keys.append(KeyDefinition(
                    id: "\(keyID)_\(slot)",
                    label: label,
                    ledIndex: slot,
                    row: row,
                    col: col,
                    x: Double(col),
                    y: Double(row),
                    width: width,
                    isKnob: isKnob
                ))
            }
        }

        guard keys.count >= 20 else { return nil }
        let totalCols = max(15, maxCol + 1)

        // If the connected board matches the exact 16-col 75% Swarm/F75 footprint, return the precision-spaced Swarm75 layout
        if totalCols == 16 && keys.count >= 78 && keys.count <= 86 {
            return KeyboardLayout(
                name: deviceName,
                keys: KreoKeyMatrix.swarm75Layout.keys,
                cols: 16,
                rows: 6,
                widthUnits: 16.0
            )
        }

        // Normalize row widths cleanly so wide keys (e.g. Spacebar, Shift, Backspace) don't overlap
        let normalizedKeys = normalizeRowPositions(keys: keys, totalCols: totalCols)
        let widthUnits = normalizedKeys.map { $0.x + $0.width }.max() ?? Double(totalCols)
        return KeyboardLayout(
            name: deviceName,
            keys: normalizedKeys,
            cols: totalCols,
            rows: 6,
            widthUnits: widthUnits
        )
    }

    private static func normalizeRowPositions(keys: [KeyDefinition], totalCols: Int) -> [KeyDefinition] {
        var result: [KeyDefinition] = []
        for row in 0..<6 {
            let rowKeys = keys.filter { $0.row == row }.sorted { $0.col < $1.col }
            var cursor = 0.0
            for k in rowKeys {
                let targetX = max(cursor, Double(k.col))
                let w = k.width
                result.append(KeyDefinition(
                    id: k.id,
                    label: k.label,
                    ledIndex: k.ledIndex,
                    row: k.row,
                    col: k.col,
                    x: targetX,
                    y: Double(row),
                    width: w,
                    isKnob: k.isKnob
                ))
                cursor = targetX + w
            }
        }
        return result
    }

    private static func labelAndWidth(forRawKeyValue raw: UInt32, slot: Int) -> (String, String, Double) {
        if raw == 0x0000002C { return ("SPACE", "Space", 3.0) }
        if raw == 0x00020000 || raw == 0x00200000 { return ("SHIFT", "Shift", 1.5) }
        if raw == 0x00000028 { return ("ENTER", "Enter", 1.5) }
        if raw == 0x0000002A { return ("BACKSPACE", "⌫", 1.5) }
        if raw == 0x0000002B { return ("TAB", "Tab", 1.25) }
        if raw == 0x00000039 { return ("CAPS", "Caps", 1.25) }
        if raw == 0x00010000 || raw == 0x00100000 { return ("CTRL", "Ctrl", 1.0) }
        if raw == 0x00040000 || raw == 0x00400000 { return ("ALT", "Alt", 1.0) }
        if raw == 0x00080000 || raw == 0x00800000 { return ("GUI", "Cmd", 1.0) }
        if raw == 0x0D000000 { return ("FN", "Fn", 1.0) }
        if raw == 0x020000E2 { return ("KNOB", "Vol", 1.0) }

        let code = Int(raw & 0xFF)
        if let label = hidCodeLabel[code] {
            return (label.uppercased(), label, 1.0)
        }
        return ("K\(slot)", "•", 1.0)
    }

    private static let hidCodeLabel: [Int: String] = [
        4: "A", 5: "B", 6: "C", 7: "D", 8: "E", 9: "F", 10: "G", 11: "H",
        12: "I", 13: "J", 14: "K", 15: "L", 16: "M", 17: "N", 18: "O", 19: "P",
        20: "Q", 21: "R", 22: "S", 23: "T", 24: "U", 25: "V", 26: "W", 27: "X",
        28: "Y", 29: "Z",
        30: "1", 31: "2", 32: "3", 33: "4", 34: "5", 35: "6", 36: "7", 37: "8", 38: "9", 39: "0",
        40: "Enter", 41: "Esc", 42: "⌫", 43: "Tab", 44: "Space", 45: "-", 46: "=",
        47: "[", 48: "]", 49: "\\", 51: ";", 52: "'", 53: "`", 54: ",", 55: ".", 56: "/",
        57: "Caps",
        58: "F1", 59: "F2", 60: "F3", 61: "F4", 62: "F5", 63: "F6",
        64: "F7", 65: "F8", 66: "F9", 67: "F10", 68: "F11", 69: "F12",
        70: "Prt", 71: "Scr", 72: "Pau", 73: "Ins", 74: "Hom", 75: "PgU",
        76: "Del", 77: "End", 78: "PgD",
        79: "→", 80: "←", 81: "↓", 82: "↑",
        83: "Num", 84: "/", 85: "*", 86: "-", 87: "+", 88: "Ent",
        89: "1", 90: "2", 91: "3", 92: "4", 93: "5", 94: "6", 95: "7", 96: "8", 97: "9", 98: "0", 99: "."
    ]
}
