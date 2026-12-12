import Foundation

/// A camera setting the app can read and change. Property codes are Panasonic's, as documented in libgphoto2.
enum SettingKind: String, CaseIterable, Identifiable {
    case aperture, shutter, iso, exposure, whiteBalance

    var id: String { rawValue }

    /// Property read for the list of allowed values (0x9108) and current value (0x9402).
    var listCode: UInt32 {
        switch self {
        case .aperture: return 0x0200_0040
        case .shutter: return 0x0200_0030
        case .iso: return 0x0200_0020
        case .exposure: return 0x0200_0060
        case .whiteBalance: return 0x0200_0050
        }
    }

    /// Property written to change the value (0x9403).
    var setCode: UInt32 { listCode + 1 }

    /// Size of the value in bytes.
    var valueSize: Int {
        switch self {
        case .shutter, .iso: return 4
        case .aperture, .exposure, .whiteBalance: return 2
        }
    }

    var title: String {
        switch self {
        case .aperture: return "Aperture"
        case .shutter: return "Shutter"
        case .iso: return "ISO"
        case .exposure: return "Exposure"
        case .whiteBalance: return "White Balance"
        }
    }
}

/// White balance: presets plus Kelvin values, shown as one list.
enum WhiteBalance {
    static let kelvinCode: UInt32 = 0x0200_0052
    /// The camera's first "color temperature" slot, used when a Kelvin value is chosen.
    static let temperatureSlot: UInt32 = 0x8010
    static let temperatureSlots: ClosedRange<UInt32> = 0x8010...0x8013
    static let kelvinRange = stride(from: 2500, through: 10000, by: 100).map { UInt32($0) }

    /// Kelvin options are encoded as 0x10000 + K so they can share a list with the presets.
    static let kelvinFlag: UInt32 = 0x1_0000

    static func name(_ preset: UInt32) -> String? {
        switch preset {
        case 0x0002: return "Auto"
        case 0x8014: return "Auto Cool"
        case 0x8015: return "Auto Warm"
        case 0x0004: return "Daylight"
        case 0x8008: return "Cloudy"
        case 0x800F: return "Shade"
        case 0x0006: return "Tungsten"
        case 0x0005: return "Fluorescent"
        case 0x0007: return "Flash"
        case 0x800B: return "White Set 1"
        case 0x800C: return "White Set 2"
        case 0x800D: return "White Set 3"
        case 0x800E: return "White Set 4"
        default: return nil
        }
    }
}

/// White balance fine-tune, −9…9 on each axis. Positive amber–blue is blue; positive green–magenta is green
/// (measured on a GH5). The camera encodes negatives as 0x8000 | magnitude.
struct FineTune: Equatable {
    static let amberBlueCode: UInt32 = 0x0200_0053
    static let greenMagentaCode: UInt32 = 0x0200_0054
    static let range = -9...9

    var ab = 0
    var gm = 0

    var isZero: Bool { ab == 0 && gm == 0 }

    /// e.g. "A2 G1".
    var label: String {
        var parts: [String] = []
        if ab != 0 { parts.append((ab > 0 ? "B" : "A") + "\(abs(ab))") }
        if gm != 0 { parts.append((gm > 0 ? "G" : "M") + "\(abs(gm))") }
        return parts.joined(separator: " ")
    }

    static func decode(_ raw: UInt32) -> Int { raw & 0x8000 != 0 ? -Int(raw & 0x7FFF) : Int(raw & 0x7FFF) }
    static func encode(_ value: Int) -> UInt32 { value < 0 ? 0x8000 | UInt32(-value) : UInt32(value) }
}

/// What the app knows about one setting.
struct SettingState: Equatable {
    var current: UInt32
    var options: [UInt32]

    var isAdjustable: Bool { options.count > 1 }
}

enum SettingFormat {
    static func label(_ kind: SettingKind, _ value: UInt32) -> String {
        switch kind {
        case .aperture:
            let f = Double(value) / 10
            return value % 10 == 0 ? "f/\(Int(f))" : String(format: "f/%.1f", f)
        case .shutter:
            if value == 0xFFFF_FFFF { return "Bulb" }
            if value & 0x8000_0000 != 0 {
                let s = Double(value & 0x7FFF_FFFF) / 1000
                return s == s.rounded() ? "\(Int(s))″" : String(format: "%.1f″", s)
            }
            let d = Double(value) / 1000
            return d == d.rounded() ? "1/\(Int(d))" : String(format: "1/%.1f", d)
        case .iso:
            if value == 0xFFFF_FFFF { return "ISO Auto" }
            if value == 0xFFFF_FFFE { return "ISO i-Auto" }
            return "ISO \(value)"
        case .exposure:
            let thirds = value & 0x8000 != 0 ? -Int(value & 0x7FFF) : Int(value)
            if thirds == 0 { return "±0" }
            let sign = thirds < 0 ? "−" : "+"
            let whole = abs(thirds) / 3, rest = abs(thirds) % 3
            let frac = rest == 1 ? "⅓" : (rest == 2 ? "⅔" : "")
            return sign + (whole > 0 ? "\(whole)" : "") + frac
        case .whiteBalance:
            if value & WhiteBalance.kelvinFlag != 0 { return "\(value & 0xFFFF)K" }
            return WhiteBalance.name(value) ?? String(format: "WB %04X", value)
        }
    }

    /// Standard third-stop apertures; the camera's list includes every tenth of a stop.
    static let thirdStops: [Double] = [1.0, 1.1, 1.2, 1.4, 1.6, 1.8, 2.0, 2.2, 2.5, 2.8, 3.2, 3.5, 4.0, 4.5, 5.0, 5.6,
                                       6.3, 7.1, 8.0, 9.0, 10, 11, 13, 14, 16, 18, 20, 22, 25, 29, 32]

    /// Trims the camera's option list to what a person would want to scroll through.
    static func options(_ kind: SettingKind, raw: [UInt32]) -> [UInt32] {
        switch kind {
        case .aperture:
            let stops = Set(thirdStops.map { UInt32(($0 * 10).rounded()) })
            return raw.filter { stops.contains($0) }.sorted()
        case .exposure:
            return raw.sorted { signed($0) < signed($1) }
        case .iso:
            let autos = raw.filter { $0 >= 0xFFFF_FFFE }.sorted(by: >)
            return autos + raw.filter { $0 < 0xFFFF_FFFE }.sorted()
        case .shutter:
            return raw
        case .whiteBalance:
            let order: [UInt32] = [0x0002, 0x8014, 0x8015, 0x0004, 0x8008, 0x800F, 0x0006, 0x0005, 0x0007,
                                   0x800B, 0x800C, 0x800D, 0x800E]
            let presets = order.filter { raw.contains($0) }
            let hasKelvin = raw.contains { WhiteBalance.temperatureSlots.contains($0) }
            return presets + (hasKelvin ? WhiteBalance.kelvinRange.map { $0 | WhiteBalance.kelvinFlag } : [])
        }
    }

    static func signed(_ v: UInt32) -> Int { v & 0x8000 != 0 ? -Int(v & 0x7FFF) : Int(v) }
}

/// Parses Panasonic property replies.
enum PanasonicProperty {
    /// 0x9402 reply: property code, value size, value.
    static func value(_ data: Data) -> UInt32? {
        let r = ByteReader(data)
        guard r.count >= 10 else { return nil }
        let size = Int(r.u32(4))
        return size == 4 ? r.u32(8) : (size == 2 ? UInt32(r.u16(8)) : nil)
    }

    /// 0x9108 reply: a header, the current value, then a counted list of allowed values.
    static func list(_ data: Data, valueSize: Int) -> (current: UInt32, options: [UInt32])? {
        let r = ByteReader(data)
        guard r.count >= 32 else { return nil }
        let base = Int(r.u32(4)) * 4 + 8
        let read: (Int) -> UInt32 = { valueSize == 4 ? r.u32($0) : UInt32(r.u16($0)) }
        guard base + valueSize + 4 <= r.count else { return nil }
        let current = read(base)
        let count = Int(r.u32(base + valueSize))
        guard count < 1000, base + valueSize + 4 + count * valueSize <= r.count else { return (current, []) }
        return (current, (0..<count).map { read(base + valueSize + 4 + $0 * valueSize) })
    }

    /// 0x9403 payload: property code, value size, value.
    static func setPayload(code: UInt32, value: UInt32, size: Int) -> Data {
        var w = ByteWriter()
        w.u32(code)
        w.u32(UInt32(size))
        if size == 4 { w.u32(value) } else { w.u16(UInt16(truncatingIfNeeded: value)) }
        return w.data
    }
}

/// Panasonic focus controls, as documented in libgphoto2 and used by S1H Native Tether.
enum Focus {
    static let modeCode: UInt32 = 0x0200_0071
    static let manual: UInt32 = 3

    static let lockAE: UInt32 = 0x0300_0021
    static let lockAF: UInt32 = 0x0300_0022
    static let lockAFAE: UInt32 = 0x0300_0023
    static let oneShotAF: UInt32 = 0x0300_0024
    static let lockClear: UInt32 = 0x0300_0025

    static let driveSelector: UInt32 = 0x0301_0011

    /// Custom ▸ Focus/Release Shutter ▸ MF Assist (0 is off). Found by reading every property before and after
    /// changing it on a GH5. While it's on, moving focus covers the middle of live view with a magnified inset.
    static let assistCode: UInt32 = 0x0200_0122
    static let assistOff: UInt32 = 0

    enum Drive: UInt16 {
        // Checked on a GH5 with the Olympus 12-40: driving 1 ends with the far wall sharp, 4 with the nearest
        // object sharp. (libgphoto2's separate "Near/Far" config sends these the other way round.)
        case farFast = 1, farSlow = 2, nearSlow = 3, nearFast = 4

        static func toward(near: Bool, fast: Bool) -> Drive {
            near ? (fast ? .nearFast : .nearSlow) : (fast ? .farFast : .farSlow)
        }
    }

    /// A fine step: a slow jog this long. Measured on the Olympus 12-40, it's a small, repeatable move.
    static let fineSeconds = 0.25
    /// A coarse step: a fast jog this long, which moves focus much further.
    static let coarseSeconds = 0.03
    /// Roughly how many fine steps a coarse step covers (measured about 9–10 on the 12-40). The tally is approximate after coarse moves.
    static let coarseInFine = 9

    /// How far a jog moves, in fine steps (negative is nearer).
    static func steps(_ drive: Drive, seconds: Double) -> Int {
        let near = drive == .nearFast || drive == .nearSlow
        let fast = drive == .nearFast || drive == .farFast
        let n = fast ? max(1, Int((seconds / coarseSeconds * Double(coarseInFine)).rounded()))
                     : max(1, Int((seconds / fineSeconds).rounded()))
        return near ? -n : n
    }

    static func modeName(_ mode: UInt32) -> String? {
        switch mode {
        case 3: return "MF"
        case 4: return "AF-S"
        case 5: return "AF-C"
        case 6: return "AF-F"
        default: return nil
        }
    }

    static func drivePayload(_ step: UInt16) -> Data {
        var w = ByteWriter()
        w.u32(driveSelector)
        w.u32(2)
        w.u16(step)
        return w.data
    }
}
