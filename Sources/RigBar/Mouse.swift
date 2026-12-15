import Foundation
import IOKit.hid

/// Glorious Model O / O- (wired), Sinowealth controller, USB 258A:0036.
///
/// Protocol (from OpenRGB's SinowealthController and gloriousctl):
///  * Feature report 5 (6 bytes) is the command channel.
///  * Send {05 11 00 00 00 00}, then read feature report 4: the 131-byte config.
///  * Write the config back as a 520-byte feature report 4 with byte 3 = 0x7B.
/// The settings live in the mouse's own memory, so they persist without software.
final class GloriousModelO {
    static let vendor = 0x258A, product = 0x0036
    static let configUsed = 131, configReport = 520

    let hid: HIDDevice

    init() throws {
        hid = try HIDDevice(vendor: Self.vendor, product: Self.product, usagePage: 0xFF00, usage: 1,
                            label: "Glorious Model O")
    }

    func command(_ cmd: UInt8, _ arg: UInt8 = 0) throws {
        try hid.setReport(kIOHIDReportTypeFeature, reportID: 5, [5, cmd, arg, 0, 0, 0])
    }

    func firmware() throws -> String {
        try command(0x01)
        let r = try hid.getFeature(reportID: 5, length: 6)
        return String(bytes: r.dropFirst(2).filter { $0 != 0 }, encoding: .ascii) ?? "?"
    }

    func readConfig() throws -> MouseConfig {
        try command(0x11)
        Thread.sleep(forTimeInterval: 0.02)
        let bytes = try hid.getFeature(reportID: 4, length: Self.configReport)
        guard bytes.count >= Self.configUsed, bytes[0] == 0x04, bytes[1] == 0x11 else {
            throw HIDError.invalid("Unexpected config from mouse (\(bytes.count) bytes: \(hex(bytes.prefix(8))) ...)")
        }
        return MouseConfig(bytes: Array(bytes.prefix(Self.configUsed)))
    }

    /// Writes a config, after saving the current one to the backup folder.
    func writeConfig(_ cfg: MouseConfig) throws {
        let current = try readConfig()
        try Backups.save(current.bytes)
        var buf = [UInt8](repeating: 0, count: Self.configReport)
        buf.replaceSubrange(0..<Self.configUsed, with: cfg.bytes)
        buf[0] = 0x04
        buf[1] = 0x11
        buf[3] = UInt8(Self.configUsed - 8) // 0x7B = "write"
        try hid.setReport(kIOHIDReportTypeFeature, reportID: 4, buf)
        // Reading straight after a write returns partial zeros; give the MCU time.
        Thread.sleep(forTimeInterval: 0.15)
        let check = try readConfig()
        var expected = cfg.bytes
        expected[3] = check.bytes[3]
        if check.bytes[4...] != expected[4...] {
            let diffs = (4..<Self.configUsed).filter { check.bytes[$0] != expected[$0] }
            throw HIDError.invalid("Mouse didn't keep the new settings (differs at bytes \(diffs.prefix(10)))." +
                                   " Restore with: rigctl mouse restore \(Backups.lastURL.path)")
        }
    }

    func debounceMs() throws -> Int {
        try command(0x1A)
        let r = try hid.getFeature(reportID: 5, length: 6)
        return Int(r[2]) * 2
    }

    func setDebounce(ms: Int) throws {
        guard (4...16).contains(ms), ms % 2 == 0 else { throw HIDError.invalid("Debounce must be an even number of ms from 4 to 16") }
        try command(0x1A, UInt8(ms / 2))
    }
}

enum MouseEffect: UInt8, CaseIterable {
    case off = 0x00, rainbow = 0x01, `static` = 0x02, spectrumBreathing = 0x03, tail = 0x04,
         spectrumCycle = 0x05, rave = 0x07, epilepsy = 0x08, wave = 0x09, breathing = 0x0A

    var name: String {
        switch self {
        case .off: "off"; case .rainbow: "rainbow"; case .static: "static"
        case .spectrumBreathing: "breathing7"; case .tail: "tail"; case .spectrumCycle: "cycle"
        case .rave: "rave"; case .epilepsy: "strobe"; case .wave: "wave"; case .breathing: "breathing"
        }
    }

    static func named(_ s: String) -> MouseEffect? { allCases.first { $0.name == s.lowercased() } }
}

/// The 131-byte config block. Offsets follow gloriousctl's packed `struct config`.
struct MouseConfig {
    var bytes: [UInt8]

    // DPI
    var xyIndependent: Bool { bytes[10] & 0x80 != 0 }
    var dpiCount: Int { Int(bytes[11] & 0x0F) }
    var activeStage: Int {
        get { Int(bytes[11] >> 4) }
        set { bytes[11] = (bytes[11] & 0x0F) | UInt8(newValue << 4) }
    }
    var enabledMask: UInt8 { bytes[12] }  // bit clear = stage in use

    func dpi(_ stage: Int) -> (x: Int, y: Int) {
        if xyIndependent {
            return ((Int(bytes[13 + stage * 2]) + 1) * 100, (Int(bytes[14 + stage * 2]) + 1) * 100)
        }
        let v = (Int(bytes[13 + stage]) + 1) * 100
        return (v, v)
    }

    func dpiColor(_ stage: Int) -> RGB {
        let o = 29 + stage * 3
        return RGB(r: bytes[o], g: bytes[o + 1], b: bytes[o + 2])
    }

    mutating func setDPIs(_ values: [Int], colors: [RGB]?) throws {
        guard (1...6).contains(values.count) else { throw HIDError.invalid("Give 1 to 6 DPI stages") }
        for v in values where !(100...12000).contains(v) || v % 100 != 0 {
            throw HIDError.invalid("DPI \(v) is out of range: use multiples of 100 from 100 to 12000")
        }
        var mask: UInt8 = 0xFF
        for (i, v) in values.enumerated() {
            let enc = UInt8(v / 100 - 1)
            if xyIndependent { bytes[13 + i * 2] = enc; bytes[14 + i * 2] = enc } else { bytes[13 + i] = enc }
            mask &= ~(1 << UInt8(i))
            if let colors, i < colors.count {
                let o = 29 + i * 3
                bytes[o] = colors[i].r; bytes[o + 1] = colors[i].g; bytes[o + 2] = colors[i].b
            }
        }
        bytes[12] = mask
        bytes[11] = (bytes[11] & 0xF0) | UInt8(values.count)
        if activeStage >= values.count { activeStage = 0 }
    }

    // Lighting
    var effect: MouseEffect? { MouseEffect(rawValue: bytes[53]) }

    /// Colors in the lighting section are stored R, B, G.
    private func rbg(at o: Int) -> RGB { RGB(r: bytes[o], g: bytes[o + 2], b: bytes[o + 1]) }
    private mutating func setRBG(_ c: RGB, at o: Int) { bytes[o] = c.r; bytes[o + 1] = c.b; bytes[o + 2] = c.g }

    var staticColor: RGB { rbg(at: 57) }
    var breathingColor: RGB { rbg(at: 126) }

    /// brightness 1...4, speed 1...3
    mutating func setLighting(_ effect: MouseEffect, colors: [RGB], brightness: Int, speed: Int, direction: Int) throws {
        guard (1...4).contains(brightness) else { throw HIDError.invalid("Brightness must be 1-4") }
        guard (1...3).contains(speed) else { throw HIDError.invalid("Speed must be 1-3") }
        let bs = UInt8(brightness << 4 | speed)
        func color(_ i: Int) throws -> RGB {
            guard i < colors.count else { throw HIDError.invalid("'\(effect.name)' needs \(i + 1) color(s)") }
            return colors[i]
        }
        bytes[53] = effect.rawValue
        switch effect {
        case .off: break
        case .rainbow: bytes[54] = bs; bytes[55] = UInt8(direction & 1)
        case .static: bytes[56] = UInt8(brightness << 4); setRBG(try color(0), at: 57)
        case .spectrumBreathing:
            bytes[60] = bs; bytes[61] = 7
            for i in 0..<7 { setRBG(i < colors.count ? colors[i] : RGB.hue(Double(i) / 7), at: 62 + i * 3) }
        case .tail: bytes[83] = bs
        case .spectrumCycle: bytes[84] = bs
        case .rave: bytes[117] = bs; setRBG(try color(0), at: 118); setRBG(try color(1), at: 121)
        case .epilepsy: break
        case .wave: bytes[124] = bs
        case .breathing: bytes[125] = bs; setRBG(try color(0), at: 126)
        }
    }

    /// Current lighting as (effect, colors, brightness 1-4, speed 1-3).
    func lightingState() -> (effect: MouseEffect, colors: [RGB], brightness: Int, speed: Int) {
        let effect = self.effect ?? .static
        func bs(_ o: Int) -> (Int, Int) {
            (max(1, min(4, Int(bytes[o] >> 4))), max(1, min(3, Int(bytes[o] & 0x0F))))
        }
        switch effect {
        case .static: return (effect, [rbg(at: 57)], max(1, min(4, Int(bytes[56] >> 4))), 2)
        case .breathing: let (b, s) = bs(125); return (effect, [rbg(at: 126)], b, s)
        case .rave: let (b, s) = bs(117); return (effect, [rbg(at: 118), rbg(at: 121)], b, s)
        case .rainbow: let (b, s) = bs(54); return (effect, [], b, s)
        case .spectrumBreathing: let (b, s) = bs(60); return (effect, [], b, s)
        case .tail: let (b, s) = bs(83); return (effect, [], b, s)
        case .spectrumCycle: let (b, s) = bs(84); return (effect, [], b, s)
        case .wave: let (b, s) = bs(124); return (effect, [], b, s)
        case .off, .epilepsy: return (effect, [], 4, 2)
        }
    }

    var dpiStages: [Int] { (0..<dpiCount).map { dpi($0).x } }

    var liftOffMM: Int? {
        switch bytes[130] { case 1: 2; case 2: 3; default: nil }
    }

    mutating func setLiftOff(mm: Int) throws {
        switch mm {
        case 2: bytes[130] = 1
        case 3: bytes[130] = 2
        default: throw HIDError.invalid("Lift-off distance must be 2 or 3 (mm)")
        }
    }
}

/// Every write saves the mouse's previous config first.
/// `mouse-original.bin` is written once and never overwritten.
enum Backups {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/rigctl", isDirectory: true)
    }
    static var lastURL: URL { folder.appendingPathComponent("mouse-last.bin") }
    static var originalURL: URL { folder.appendingPathComponent("mouse-original.bin") }

    static func save(_ bytes: [UInt8]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: originalURL.path) {
            try Data(bytes).write(to: originalURL)
        }
        try Data(bytes).write(to: lastURL)
    }
}
