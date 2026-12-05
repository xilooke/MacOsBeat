import Foundation

public struct LEDColor: Equatable, Hashable, Codable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(red: Double, green: Double, blue: Double) {
        self.r = UInt8((min(max(red, 0.0), 1.0) * 255.0).rounded())
        self.g = UInt8((min(max(green, 0.0), 1.0) * 255.0).rounded())
        self.b = UInt8((min(max(blue, 0.0), 1.0) * 255.0).rounded())
    }

    public static let black = LEDColor(0, 0, 0)
    public static let white = LEDColor(255, 255, 255)

    public var rf: Double { Double(r) / 255.0 }
    public var gf: Double { Double(g) / 255.0 }
    public var bf: Double { Double(b) / 255.0 }

    public var hexString: String {
        String(format: "#%02x%02x%02x", r, g, b)
    }

    public init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.r = UInt8((value >> 16) & 0xFF)
        self.g = UInt8((value >> 8) & 0xFF)
        self.b = UInt8(value & 0xFF)
    }

    public func scaled(by factor: Double) -> LEDColor {
        let clamped = min(max(factor, 0.0), 1.0)
        return LEDColor(
            red: rf * clamped,
            green: gf * clamped,
            blue: bf * clamped
        )
    }

    public func blended(with other: LEDColor, t: Double) -> LEDColor {
        let f = min(max(t, 0.0), 1.0)
        return LEDColor(
            red: rf + (other.rf - rf) * f,
            green: gf + (other.gf - gf) * f,
            blue: bf + (other.bf - bf) * f
        )
    }

    public func added(with other: LEDColor, weight: Double = 1.0) -> LEDColor {
        let w = max(weight, 0.0)
        return LEDColor(
            red: min(1.0, rf + other.rf * w),
            green: min(1.0, gf + other.gf * w),
            blue: min(1.0, bf + other.bf * w)
        )
    }

    public static func fromHSV(h: Double, s: Double, v: Double) -> LEDColor {
        let hue = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let sat = min(max(s, 0.0), 1.0)
        let val = min(max(v, 0.0), 1.0)

        if sat <= 0.0001 {
            return LEDColor(red: val, green: val, blue: val)
        }

        let sector = hue * 6.0
        let i = Int(floor(sector)) % 6
        let f = sector - floor(sector)
        let p = val * (1.0 - sat)
        let q = val * (1.0 - sat * f)
        let t = val * (1.0 - sat * (1.0 - f))

        switch i {
        case 0: return LEDColor(red: val, green: t, blue: p)
        case 1: return LEDColor(red: q, green: val, blue: p)
        case 2: return LEDColor(red: p, green: val, blue: t)
        case 3: return LEDColor(red: p, green: q, blue: val)
        case 4: return LEDColor(red: t, green: p, blue: val)
        default: return LEDColor(red: val, green: p, blue: q)
        }
    }

    public func toHSV() -> (h: Double, s: Double, v: Double) {
        let maxC = max(rf, max(gf, bf))
        let minC = min(rf, min(gf, bf))
        let delta = maxC - minC

        var hue = 0.0
        if delta > 0.0001 {
            if maxC == rf {
                hue = ((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == gf {
                hue = (bf - rf) / delta + 2.0
            } else {
                hue = (rf - gf) / delta + 4.0
            }
            hue /= 6.0
            if hue < 0 { hue += 1.0 }
        }

        let sat = maxC > 0.0001 ? delta / maxC : 0.0
        return (hue, sat, maxC)
    }

    public func boostedVibrancy(minSaturation: Double = 0.65, minValue: Double = 0.45) -> LEDColor {
        let (h, s, v) = toHSV()
        let nextS = s < 0.08 ? s : max(s, minSaturation)
        let nextV = max(v, minValue)
        return LEDColor.fromHSV(h: h, s: nextS, v: nextV)
    }
}

public enum StreamProtocolMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case liveInterleaved = "live_interleaved"
    case livePlanar = "live_planar"
    case customPlanar = "custom_planar"
    case globalStatic = "global_static"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .liveInterleaved: return "Live Per-Key (0x08 Interleaved)"
        case .livePlanar: return "Live Per-Key (0x08 Planar)"
        case .customPlanar: return "Custom Per-Key (0x06 Planar)"
        case .globalStatic: return "Global Static Pulse (0x0A/0x04)"
        }
    }
}

public struct KeyDefinition: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let ledIndex: Int
    public let row: Int
    public let col: Int
    public let x: Double      // Physical left edge in key units (0...16)
    public let y: Double      // Physical top edge in key units (0...6)
    public let width: Double  // Physical width in key units
    public let isKnob: Bool

    public var centerX: Double { (x + width * 0.5) / 16.0 }
    public var centerY: Double { (y + 0.5) / 6.0 }

    public func normalizedX(widthUnits: Double) -> Double {
        (x + width * 0.5) / max(1.0, widthUnits)
    }

    public func normalizedY(rowCount: Int) -> Double {
        (y + 0.5) / max(1.0, Double(rowCount))
    }

    public init(
        id: String,
        label: String,
        ledIndex: Int,
        row: Int,
        col: Int,
        x: Double,
        y: Double,
        width: Double = 1.0,
        isKnob: Bool = false
    ) {
        self.id = id
        self.label = label
        self.ledIndex = ledIndex
        self.row = row
        self.col = col
        self.x = x
        self.y = y
        self.width = width
        self.isKnob = isKnob
    }
}

public enum KreoKeyMatrix {
    public static let totalLEDCount = 126
    public static let rows = 6
    public static let cols = 16

    /// Physical layout of the Kreo Swarm 75 (82 keys + top-right rotary encoder slot).
    /// `ledIndex` matches hardware `0x258A:0x010C` slots (`col * 6 + row`).
    public static let keys: [KeyDefinition] = {
        var list: [KeyDefinition] = []

        // Row 0: Function row (with standard 0.25u gaps so total width = 16.0u)
        list.append(KeyDefinition(id: "ESC", label: "Esc", ledIndex: 0, row: 0, col: 0, x: 0.0, y: 0))
        let fKeys: [(String, String, Int, Int, Double)] = [
            ("F1", "F1", 12, 2, 1.35), ("F2", "F2", 18, 3, 2.35), ("F3", "F3", 24, 4, 3.35), ("F4", "F4", 30, 5, 4.35),
            ("F5", "F5", 36, 6, 5.60), ("F6", "F6", 42, 7, 6.60), ("F7", "F7", 48, 8, 7.60), ("F8", "F8", 54, 9, 8.60),
            ("F9", "F9", 60, 10, 9.85), ("F10", "F10", 66, 11, 10.85), ("F11", "F11", 72, 12, 11.85), ("F12", "F12", 78, 13, 12.85),
            ("PRINTSCREEN", "PrtSc", 84, 14, 14.0),
        ]
        for (id, label, led, col, x) in fKeys {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 0, col: col, x: x, y: 0))
        }
        list.append(KeyDefinition(id: "KNOB", label: "Vol", ledIndex: 90, row: 0, col: 15, x: 15.0, y: 0, width: 1.0, isKnob: true))

        // Row 1: Number row
        let row1: [(String, String, Int, Int, Double)] = [
            ("GRAVE", "`", 1, 0, 1.0), ("1", "1", 7, 1, 1.0), ("2", "2", 13, 2, 1.0),
            ("3", "3", 19, 3, 1.0), ("4", "4", 25, 4, 1.0), ("5", "5", 31, 5, 1.0),
            ("6", "6", 37, 6, 1.0), ("7", "7", 43, 7, 1.0), ("8", "8", 49, 8, 1.0),
            ("9", "9", 55, 9, 1.0), ("0", "0", 61, 10, 1.0), ("MINUS", "-", 67, 11, 1.0),
            ("EQUAL", "=", 73, 12, 1.0), ("BACKSPACE", "⌫", 79, 13, 2.0), ("DELETE", "Del", 91, 15, 1.0)
        ]
        var x = 0.0
        for (id, label, led, col, w) in row1 {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 1, col: col, x: x, y: 1, width: w))
            x += w
        }

        // Row 2: QWERTY row
        let row2: [(String, String, Int, Int, Double)] = [
            ("TAB", "Tab", 2, 0, 1.5), ("Q", "Q", 8, 1, 1.0), ("W", "W", 14, 2, 1.0),
            ("E", "E", 20, 3, 1.0), ("R", "R", 26, 4, 1.0), ("T", "T", 32, 5, 1.0),
            ("Y", "Y", 38, 6, 1.0), ("U", "U", 44, 7, 1.0), ("I", "I", 50, 8, 1.0),
            ("O", "O", 56, 9, 1.0), ("P", "P", 62, 10, 1.0), ("LBRACKET", "[", 68, 11, 1.0),
            ("RBRACKET", "]", 74, 12, 1.0), ("BACKSLASH", "\\", 80, 13, 1.5), ("PAGEUP", "PgUp", 92, 15, 1.0)
        ]
        x = 0.0
        for (id, label, led, col, w) in row2 {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 2, col: col, x: x, y: 2, width: w))
            x += w
        }

        // Row 3: Home row
        let row3: [(String, String, Int, Int, Double)] = [
            ("CAPSLOCK", "Caps", 3, 0, 1.75), ("A", "A", 9, 1, 1.0), ("S", "S", 15, 2, 1.0),
            ("D", "D", 21, 3, 1.0), ("F", "F", 27, 4, 1.0), ("G", "G", 33, 5, 1.0),
            ("H", "H", 39, 6, 1.0), ("J", "J", 45, 7, 1.0), ("K", "K", 51, 8, 1.0),
            ("L", "L", 57, 9, 1.0), ("SEMICOLON", ";", 63, 10, 1.0), ("QUOTE", "'", 69, 11, 1.0),
            ("ENTER", "Enter", 81, 13, 2.25), ("PAGEDOWN", "PgDn", 93, 15, 1.0)
        ]
        x = 0.0
        for (id, label, led, col, w) in row3 {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 3, col: col, x: x, y: 3, width: w))
            x += w
        }

        // Row 4: Shift row
        let row4: [(String, String, Int, Int, Double)] = [
            ("LSHIFT", "Shift", 4, 0, 2.25), ("Z", "Z", 10, 1, 1.0), ("X", "X", 16, 2, 1.0),
            ("C", "C", 22, 3, 1.0), ("V", "V", 28, 4, 1.0), ("B", "B", 34, 5, 1.0),
            ("N", "N", 40, 6, 1.0), ("M", "M", 46, 7, 1.0), ("COMMA", ",", 52, 8, 1.0),
            ("DOT", ".", 58, 9, 1.0), ("SLASH", "/", 64, 10, 1.0), ("RSHIFT", "Shift", 82, 12, 1.75),
            ("UP", "↑", 88, 14, 1.0), ("END", "End", 94, 15, 1.0)
        ]
        x = 0.0
        for (id, label, led, col, w) in row4 {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 4, col: col, x: x, y: 4, width: w))
            x += w
        }

        // Row 5: Bottom modifier + Spacebar + Arrows row
        let row5: [(String, String, Int, Int, Double)] = [
            ("LCTRL", "Ctrl", 5, 0, 1.25), ("LGUI", "Opt", 11, 1, 1.25), ("LALT", "Cmd", 17, 2, 1.25),
            ("SPACE", "Space", 35, 5, 6.25), ("RALT", "Cmd", 53, 8, 1.0), ("FN", "Fn", 59, 9, 1.0),
            ("RCTRL", "Ctrl", 65, 10, 1.0), ("LEFT", "←", 83, 13, 1.0), ("DOWN", "↓", 89, 14, 1.0),
            ("RIGHT", "→", 95, 15, 1.0)
        ]
        x = 0.0
        for (id, label, led, col, w) in row5 {
            list.append(KeyDefinition(id: id, label: label, ledIndex: led, row: 5, col: col, x: x, y: 5, width: w))
            x += w
        }

        return list
    }()

    public static let keyByLEDIndex: [Int: KeyDefinition] = {
        Dictionary(uniqueKeysWithValues: keys.map { ($0.ledIndex, $0) })
    }()

    public static let keysByRow: [[KeyDefinition]] = {
        (0..<rows).map { r in keys.filter { $0.row == r }.sorted { $0.x < $1.x } }
    }()

    public static let swarm75Layout = KeyboardLayout(
        name: "75% (Kreo Swarm / Aula F75 / RK R75)",
        keys: keys,
        cols: 16,
        rows: 6,
        widthUnits: 16.0
    )

    public static let compact68Layout: KeyboardLayout = {
        var list: [KeyDefinition] = []
        let specs: [(Int, [(String, String, Int, Double, Double)])] = [
            (0, [
                ("ESC", "Esc", 0, 0.0, 1.0), ("1", "1", 1, 1.0, 1.0), ("2", "2", 2, 2.0, 1.0),
                ("3", "3", 3, 3.0, 1.0), ("4", "4", 4, 4.0, 1.0), ("5", "5", 5, 5.0, 1.0),
                ("6", "6", 6, 6.0, 1.0), ("7", "7", 7, 7.0, 1.0), ("8", "8", 8, 8.0, 1.0),
                ("9", "9", 9, 9.0, 1.0), ("0", "0", 10, 10.0, 1.0), ("MINUS", "-", 11, 11.0, 1.0),
                ("EQUAL", "=", 12, 12.0, 1.0), ("BACKSPACE", "⌫", 13, 13.0, 2.0), ("INS", "Ins", 15, 15.0, 1.0)
            ]),
            (1, [
                ("TAB", "Tab", 0, 0.0, 1.5), ("Q", "Q", 1, 1.5, 1.0), ("W", "W", 2, 2.5, 1.0),
                ("E", "E", 3, 3.5, 1.0), ("R", "R", 4, 4.5, 1.0), ("T", "T", 5, 5.5, 1.0),
                ("Y", "Y", 6, 6.5, 1.0), ("U", "U", 7, 7.5, 1.0), ("I", "I", 8, 8.5, 1.0),
                ("O", "O", 9, 9.5, 1.0), ("P", "P", 10, 10.5, 1.0), ("LBRACKET", "[", 11, 11.5, 1.0),
                ("RBRACKET", "]", 12, 12.5, 1.0), ("BACKSLASH", "\\", 13, 13.5, 1.5), ("DELETE", "Del", 15, 15.0, 1.0)
            ]),
            (2, [
                ("CAPSLOCK", "Caps", 0, 0.0, 1.75), ("A", "A", 1, 1.75, 1.0), ("S", "S", 2, 2.75, 1.0),
                ("D", "D", 3, 3.75, 1.0), ("F", "F", 4, 4.75, 1.0), ("G", "G", 5, 5.75, 1.0),
                ("H", "H", 6, 6.75, 1.0), ("J", "J", 7, 7.75, 1.0), ("K", "K", 8, 8.75, 1.0),
                ("L", "L", 9, 9.75, 1.0), ("SEMICOLON", ";", 10, 10.75, 1.0), ("QUOTE", "'", 11, 11.75, 1.0),
                ("ENTER", "Enter", 13, 12.75, 2.25), ("PAGEUP", "PgUp", 15, 15.0, 1.0)
            ]),
            (3, [
                ("LSHIFT", "Shift", 0, 0.0, 2.25), ("Z", "Z", 1, 2.25, 1.0), ("X", "X", 2, 3.25, 1.0),
                ("C", "C", 3, 4.25, 1.0), ("V", "V", 4, 5.25, 1.0), ("B", "B", 5, 6.25, 1.0),
                ("N", "N", 6, 7.25, 1.0), ("M", "M", 7, 8.25, 1.0), ("COMMA", ",", 8, 9.25, 1.0),
                ("DOT", ".", 9, 10.25, 1.0), ("SLASH", "/", 10, 11.25, 1.0), ("RSHIFT", "Shift", 12, 12.25, 1.75),
                ("UP", "↑", 14, 14.0, 1.0), ("PAGEDOWN", "PgDn", 15, 15.0, 1.0)
            ]),
            (4, [
                ("LCTRL", "Ctrl", 0, 0.0, 1.25), ("LGUI", "Opt", 1, 1.25, 1.25), ("LALT", "Cmd", 2, 2.5, 1.25),
                ("SPACE", "Space", 5, 3.75, 6.25), ("RALT", "Cmd", 8, 10.0, 1.0), ("FN", "Fn", 9, 11.0, 1.0),
                ("RCTRL", "Ctrl", 10, 12.0, 1.0), ("LEFT", "←", 13, 13.0, 1.0), ("DOWN", "↓", 14, 14.0, 1.0),
                ("RIGHT", "→", 15, 15.0, 1.0)
            ])
        ]
        for (row, items) in specs {
            for (id, label, col, x, w) in items {
                list.append(KeyDefinition(
                    id: id, label: label, ledIndex: col * 6 + row,
                    row: row, col: col, x: x, y: Double(row), width: w
                ))
            }
        }
        return KeyboardLayout(name: "65% / 68-Key", keys: list, cols: 16, rows: 5, widthUnits: 16.0)
    }()

    public static let tkl87Layout: KeyboardLayout = {
        var list: [KeyDefinition] = []
        let specs: [(Int, [(String, String, Int, Double, Double)])] = [
            (0, [
                ("ESC", "Esc", 0, 0.0, 1.0),
                ("F1", "F1", 1, 2.0, 1.0), ("F2", "F2", 2, 3.0, 1.0), ("F3", "F3", 3, 4.0, 1.0), ("F4", "F4", 4, 5.0, 1.0),
                ("F5", "F5", 5, 6.5, 1.0), ("F6", "F6", 6, 7.5, 1.0), ("F7", "F7", 7, 8.5, 1.0), ("F8", "F8", 8, 9.5, 1.0),
                ("F9", "F9", 9, 11.0, 1.0), ("F10", "F10", 10, 12.0, 1.0), ("F11", "F11", 11, 13.0, 1.0), ("F12", "F12", 12, 14.0, 1.0),
                ("PRINTSCREEN", "Prt", 15, 15.25, 1.0), ("SCROLLLOCK", "Scr", 16, 16.25, 1.0), ("PAUSE", "Pau", 17, 17.25, 1.0)
            ]),
            (1, [
                ("GRAVE", "`", 0, 0.0, 1.0), ("1", "1", 1, 1.0, 1.0), ("2", "2", 2, 2.0, 1.0),
                ("3", "3", 3, 3.0, 1.0), ("4", "4", 4, 4.0, 1.0), ("5", "5", 5, 5.0, 1.0),
                ("6", "6", 6, 6.0, 1.0), ("7", "7", 7, 7.0, 1.0), ("8", "8", 8, 8.0, 1.0),
                ("9", "9", 9, 9.0, 1.0), ("0", "0", 10, 10.0, 1.0), ("MINUS", "-", 11, 11.0, 1.0),
                ("EQUAL", "=", 12, 12.0, 1.0), ("BACKSPACE", "⌫", 13, 13.0, 2.0),
                ("INS", "Ins", 15, 15.25, 1.0), ("HOME", "Hom", 16, 16.25, 1.0), ("PAGEUP", "PgU", 17, 17.25, 1.0)
            ]),
            (2, [
                ("TAB", "Tab", 0, 0.0, 1.5), ("Q", "Q", 1, 1.5, 1.0), ("W", "W", 2, 2.5, 1.0),
                ("E", "E", 3, 3.5, 1.0), ("R", "R", 4, 4.5, 1.0), ("T", "T", 5, 5.5, 1.0),
                ("Y", "Y", 6, 6.5, 1.0), ("U", "U", 7, 7.5, 1.0), ("I", "I", 8, 8.5, 1.0),
                ("O", "O", 9, 9.5, 1.0), ("P", "P", 10, 10.5, 1.0), ("LBRACKET", "[", 11, 11.5, 1.0),
                ("RBRACKET", "]", 12, 12.5, 1.0), ("BACKSLASH", "\\", 13, 13.5, 1.5),
                ("DELETE", "Del", 15, 15.25, 1.0), ("END", "End", 16, 16.25, 1.0), ("PAGEDOWN", "PgD", 17, 17.25, 1.0)
            ]),
            (3, [
                ("CAPSLOCK", "Caps", 0, 0.0, 1.75), ("A", "A", 1, 1.75, 1.0), ("S", "S", 2, 2.75, 1.0),
                ("D", "D", 3, 3.75, 1.0), ("F", "F", 4, 4.75, 1.0), ("G", "G", 5, 5.75, 1.0),
                ("H", "H", 6, 6.75, 1.0), ("J", "J", 7, 7.75, 1.0), ("K", "K", 8, 8.75, 1.0),
                ("L", "L", 9, 9.75, 1.0), ("SEMICOLON", ";", 10, 10.75, 1.0), ("QUOTE", "'", 11, 11.75, 1.0),
                ("ENTER", "Enter", 13, 12.75, 2.25)
            ]),
            (4, [
                ("LSHIFT", "Shift", 0, 0.0, 2.25), ("Z", "Z", 1, 2.25, 1.0), ("X", "X", 2, 3.25, 1.0),
                ("C", "C", 3, 4.25, 1.0), ("V", "V", 4, 5.25, 1.0), ("B", "B", 5, 6.25, 1.0),
                ("N", "N", 6, 7.25, 1.0), ("M", "M", 7, 8.25, 1.0), ("COMMA", ",", 8, 9.25, 1.0),
                ("DOT", ".", 9, 10.25, 1.0), ("SLASH", "/", 10, 11.25, 1.0), ("RSHIFT", "Shift", 12, 12.25, 2.75),
                ("UP", "↑", 16, 16.25, 1.0)
            ]),
            (5, [
                ("LCTRL", "Ctrl", 0, 0.0, 1.25), ("LGUI", "Opt", 1, 1.25, 1.25), ("LALT", "Cmd", 2, 2.5, 1.25),
                ("SPACE", "Space", 5, 3.75, 6.25), ("RALT", "Cmd", 9, 10.0, 1.25), ("FN", "Fn", 10, 11.25, 1.25),
                ("APP", "Menu", 11, 12.5, 1.25), ("RCTRL", "Ctrl", 13, 13.75, 1.25),
                ("LEFT", "←", 15, 15.25, 1.0), ("DOWN", "↓", 16, 16.25, 1.0), ("RIGHT", "→", 17, 17.25, 1.0)
            ])
        ]
        for (row, items) in specs {
            for (id, label, col, x, w) in items {
                list.append(KeyDefinition(
                    id: id, label: label, ledIndex: col * 6 + row,
                    row: row, col: col, x: x, y: Double(row), width: w
                ))
            }
        }
        return KeyboardLayout(name: "TKL 87%", keys: list, cols: 18, rows: 6, widthUnits: 18.25)
    }()

    public static let compact99Layout: KeyboardLayout = {
        var list: [KeyDefinition] = []
        let specs: [(Int, [(String, String, Int, Double, Double)])] = [
            (0, [
                ("ESC", "Esc", 0, 0.0, 1.0),
                ("F1", "F1", 2, 1.25, 1.0), ("F2", "F2", 3, 2.25, 1.0), ("F3", "F3", 4, 3.25, 1.0), ("F4", "F4", 5, 4.25, 1.0),
                ("F5", "F5", 6, 5.5, 1.0), ("F6", "F6", 7, 6.5, 1.0), ("F7", "F7", 8, 7.5, 1.0), ("F8", "F8", 9, 8.5, 1.0),
                ("F9", "F9", 10, 9.75, 1.0), ("F10", "F10", 11, 10.75, 1.0), ("F11", "F11", 12, 11.75, 1.0), ("F12", "F12", 13, 12.75, 1.0),
                ("DELETE", "Del", 14, 14.0, 1.0),
                ("INS", "Ins", 15, 15.25, 1.0), ("HOME", "Hom", 16, 16.25, 1.0), ("END", "End", 17, 17.25, 1.0), ("PGUP", "PgU", 18, 18.25, 1.0)
            ]),
            (1, [
                ("GRAVE", "`", 0, 0.0, 1.0), ("1", "1", 1, 1.0, 1.0), ("2", "2", 2, 2.0, 1.0),
                ("3", "3", 3, 3.0, 1.0), ("4", "4", 4, 4.0, 1.0), ("5", "5", 5, 5.0, 1.0),
                ("6", "6", 6, 6.0, 1.0), ("7", "7", 7, 7.0, 1.0), ("8", "8", 8, 8.0, 1.0),
                ("9", "9", 9, 9.0, 1.0), ("0", "0", 10, 10.0, 1.0), ("MINUS", "-", 11, 11.0, 1.0),
                ("EQUAL", "=", 12, 12.0, 1.0), ("BACKSPACE", "⌫", 13, 13.0, 2.0),
                ("NUMLOCK", "Num", 15, 15.25, 1.0), ("KP_SLASH", "/", 16, 16.25, 1.0), ("KP_MUL", "*", 17, 17.25, 1.0), ("KP_MINUS", "-", 18, 18.25, 1.0)
            ]),
            (2, [
                ("TAB", "Tab", 0, 0.0, 1.5), ("Q", "Q", 1, 1.5, 1.0), ("W", "W", 2, 2.5, 1.0),
                ("E", "E", 3, 3.5, 1.0), ("R", "R", 4, 4.5, 1.0), ("T", "T", 5, 5.5, 1.0),
                ("Y", "Y", 6, 6.5, 1.0), ("U", "U", 7, 7.5, 1.0), ("I", "I", 8, 8.5, 1.0),
                ("O", "O", 9, 9.5, 1.0), ("P", "P", 10, 10.5, 1.0), ("LBRACKET", "[", 11, 11.5, 1.0),
                ("RBRACKET", "]", 12, 12.5, 1.0), ("BACKSLASH", "\\", 13, 13.5, 1.5),
                ("KP_7", "7", 15, 15.25, 1.0), ("KP_8", "8", 16, 16.25, 1.0), ("KP_9", "9", 17, 17.25, 1.0), ("KP_PLUS", "+", 18, 18.25, 1.0)
            ]),
            (3, [
                ("CAPSLOCK", "Caps", 0, 0.0, 1.75), ("A", "A", 1, 1.75, 1.0), ("S", "S", 2, 2.75, 1.0),
                ("D", "D", 3, 3.75, 1.0), ("F", "F", 4, 4.75, 1.0), ("G", "G", 5, 5.75, 1.0),
                ("H", "H", 6, 6.75, 1.0), ("J", "J", 7, 7.75, 1.0), ("K", "K", 8, 8.75, 1.0),
                ("L", "L", 9, 9.75, 1.0), ("SEMICOLON", ";", 10, 10.75, 1.0), ("QUOTE", "'", 11, 11.75, 1.0),
                ("ENTER", "Enter", 13, 12.75, 2.25),
                ("KP_4", "4", 15, 15.25, 1.0), ("KP_5", "5", 16, 16.25, 1.0), ("KP_6", "6", 17, 17.25, 1.0), ("PGDN", "PgD", 18, 18.25, 1.0)
            ]),
            (4, [
                ("LSHIFT", "Shift", 0, 0.0, 2.25), ("Z", "Z", 1, 2.25, 1.0), ("X", "X", 2, 3.25, 1.0),
                ("C", "C", 3, 4.25, 1.0), ("V", "V", 4, 5.25, 1.0), ("B", "B", 5, 6.25, 1.0),
                ("N", "N", 6, 7.25, 1.0), ("M", "M", 7, 8.25, 1.0), ("COMMA", ",", 8, 9.25, 1.0),
                ("DOT", ".", 9, 10.25, 1.0), ("SLASH", "/", 10, 11.25, 1.0), ("RSHIFT", "Shift", 12, 12.25, 1.75),
                ("UP", "↑", 14, 14.0, 1.0),
                ("KP_1", "1", 15, 15.25, 1.0), ("KP_2", "2", 16, 16.25, 1.0), ("KP_3", "3", 17, 17.25, 1.0), ("KP_ENTER", "Ent", 18, 18.25, 1.0)
            ]),
            (5, [
                ("LCTRL", "Ctrl", 0, 0.0, 1.25), ("LGUI", "Opt", 1, 1.25, 1.25), ("LALT", "Cmd", 2, 2.5, 1.25),
                ("SPACE", "Space", 5, 3.75, 6.25), ("RALT", "Cmd", 8, 10.0, 1.0), ("FN", "Fn", 9, 11.0, 1.0),
                ("LEFT", "←", 12, 12.0, 1.0), ("DOWN", "↓", 13, 13.0, 1.0), ("RIGHT", "→", 14, 14.0, 1.0),
                ("KP_0", "0", 16, 15.25, 2.0), ("KP_DOT", ".", 17, 17.25, 1.0), ("KP_EQ", "Ent", 18, 18.25, 1.0)
            ])
        ]
        for (row, items) in specs {
            for (id, label, col, x, w) in items {
                list.append(KeyDefinition(
                    id: id, label: label, ledIndex: col * 6 + row,
                    row: row, col: col, x: x, y: Double(row), width: w
                ))
            }
        }
        return KeyboardLayout(name: "96% / 99-Key", keys: list, cols: 19, rows: 6, widthUnits: 19.25)
    }()

    public static let full104Layout: KeyboardLayout = {
        var list: [KeyDefinition] = []
        let specs: [(Int, [(String, String, Int, Double, Double)])] = [
            (0, [
                ("ESC", "Esc", 0, 0.0, 1.0),
                ("F1", "F1", 1, 2.0, 1.0), ("F2", "F2", 2, 3.0, 1.0), ("F3", "F3", 3, 4.0, 1.0), ("F4", "F4", 4, 5.0, 1.0),
                ("F5", "F5", 5, 6.5, 1.0), ("F6", "F6", 6, 7.5, 1.0), ("F7", "F7", 7, 8.5, 1.0), ("F8", "F8", 8, 9.5, 1.0),
                ("F9", "F9", 9, 11.0, 1.0), ("F10", "F10", 10, 12.0, 1.0), ("F11", "F11", 11, 13.0, 1.0), ("F12", "F12", 12, 14.0, 1.0),
                ("PRINTSCREEN", "Prt", 14, 15.25, 1.0), ("SCROLLLOCK", "Scr", 15, 16.25, 1.0), ("PAUSE", "Pau", 16, 17.25, 1.0)
            ]),
            (1, [
                ("GRAVE", "`", 0, 0.0, 1.0), ("1", "1", 1, 1.0, 1.0), ("2", "2", 2, 2.0, 1.0),
                ("3", "3", 3, 3.0, 1.0), ("4", "4", 4, 4.0, 1.0), ("5", "5", 5, 5.0, 1.0),
                ("6", "6", 6, 6.0, 1.0), ("7", "7", 7, 7.0, 1.0), ("8", "8", 8, 8.0, 1.0),
                ("9", "9", 9, 9.0, 1.0), ("0", "0", 10, 10.0, 1.0), ("MINUS", "-", 11, 11.0, 1.0),
                ("EQUAL", "=", 12, 12.0, 1.0), ("BACKSPACE", "⌫", 13, 13.0, 2.0),
                ("INS", "Ins", 14, 15.25, 1.0), ("HOME", "Hom", 15, 16.25, 1.0), ("PAGEUP", "PgU", 16, 17.25, 1.0),
                ("NUMLOCK", "Num", 17, 18.5, 1.0), ("KP_SLASH", "/", 18, 19.5, 1.0), ("KP_MUL", "*", 19, 20.5, 1.0), ("KP_MINUS", "-", 20, 21.5, 1.0)
            ]),
            (2, [
                ("TAB", "Tab", 0, 0.0, 1.5), ("Q", "Q", 1, 1.5, 1.0), ("W", "W", 2, 2.5, 1.0),
                ("E", "E", 3, 3.5, 1.0), ("R", "R", 4, 4.5, 1.0), ("T", "T", 5, 5.5, 1.0),
                ("Y", "Y", 6, 6.5, 1.0), ("U", "U", 7, 7.5, 1.0), ("I", "I", 8, 8.5, 1.0),
                ("O", "O", 9, 9.5, 1.0), ("P", "P", 10, 10.5, 1.0), ("LBRACKET", "[", 11, 11.5, 1.0),
                ("RBRACKET", "]", 12, 12.5, 1.0), ("BACKSLASH", "\\", 13, 13.5, 1.5),
                ("DELETE", "Del", 14, 15.25, 1.0), ("END", "End", 15, 16.25, 1.0), ("PAGEDOWN", "PgD", 16, 17.25, 1.0),
                ("KP_7", "7", 17, 18.5, 1.0), ("KP_8", "8", 18, 19.5, 1.0), ("KP_9", "9", 19, 20.5, 1.0), ("KP_PLUS", "+", 20, 21.5, 1.0)
            ]),
            (3, [
                ("CAPSLOCK", "Caps", 0, 0.0, 1.75), ("A", "A", 1, 1.75, 1.0), ("S", "S", 2, 2.75, 1.0),
                ("D", "D", 3, 3.75, 1.0), ("F", "F", 4, 4.75, 1.0), ("G", "G", 5, 5.75, 1.0),
                ("H", "H", 6, 6.75, 1.0), ("J", "J", 7, 7.75, 1.0), ("K", "K", 8, 8.75, 1.0),
                ("L", "L", 9, 9.75, 1.0), ("SEMICOLON", ";", 10, 10.75, 1.0), ("QUOTE", "'", 11, 11.75, 1.0),
                ("ENTER", "Enter", 13, 12.75, 2.25),
                ("KP_4", "4", 17, 18.5, 1.0), ("KP_5", "5", 18, 19.5, 1.0), ("KP_6", "6", 19, 20.5, 1.0)
            ]),
            (4, [
                ("LSHIFT", "Shift", 0, 0.0, 2.25), ("Z", "Z", 1, 2.25, 1.0), ("X", "X", 2, 3.25, 1.0),
                ("C", "C", 3, 4.25, 1.0), ("V", "V", 4, 5.25, 1.0), ("B", "B", 5, 6.25, 1.0),
                ("N", "N", 6, 7.25, 1.0), ("M", "M", 7, 8.25, 1.0), ("COMMA", ",", 8, 9.25, 1.0),
                ("DOT", ".", 9, 10.25, 1.0), ("SLASH", "/", 10, 11.25, 1.0), ("RSHIFT", "Shift", 12, 12.25, 2.75),
                ("UP", "↑", 15, 16.25, 1.0),
                ("KP_1", "1", 17, 18.5, 1.0), ("KP_2", "2", 18, 19.5, 1.0), ("KP_3", "3", 19, 20.5, 1.0), ("KP_ENTER", "Ent", 20, 21.5, 1.0)
            ]),
            (5, [
                ("LCTRL", "Ctrl", 0, 0.0, 1.25), ("LGUI", "Opt", 1, 1.25, 1.25), ("LALT", "Cmd", 2, 2.5, 1.25),
                ("SPACE", "Space", 5, 3.75, 6.25), ("RALT", "Cmd", 9, 10.0, 1.25), ("FN", "Fn", 10, 11.25, 1.25),
                ("APP", "Menu", 11, 12.5, 1.25), ("RCTRL", "Ctrl", 13, 13.75, 1.25),
                ("LEFT", "←", 14, 15.25, 1.0), ("DOWN", "↓", 15, 16.25, 1.0), ("RIGHT", "→", 16, 17.25, 1.0),
                ("KP_0", "0", 17, 18.5, 2.0), ("KP_DOT", ".", 19, 20.5, 1.0)
            ])
        ]
        for (row, items) in specs {
            for (id, label, col, x, w) in items {
                list.append(KeyDefinition(
                    id: id, label: label, ledIndex: col * 6 + row,
                    row: row, col: col, x: x, y: Double(row), width: w
                ))
            }
        }
        return KeyboardLayout(name: "Full 100% (104-Key)", keys: list, cols: 21, rows: 6, widthUnits: 22.5)
    }()
}
