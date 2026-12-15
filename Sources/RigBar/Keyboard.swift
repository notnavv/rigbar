import Foundation
import IOKit.hid

/// HyperX Alloy Origins Core, USB 0951:16E6 (HP-branded: 03F0:098F).
///
/// Protocol (from OpenRGB's HyperXAlloyOriginsCoreController):
///  * Vendor interface 2, usage page 0xFF13, 64-byte output reports, no report IDs.
///  * Per-key colors: a 380-byte buffer for 94 LED slots, sent as 7 packets of
///    {A2, seq, 00, len, data...}. Within each 48-byte segment of 12 LEDs:
///    6 G + 2 pad, 6 G + 2 pad, 6 R + 2 pad, 6 R + 2 pad, 6 B + 2 pad, 6 B + 2 pad.
///  * Brightness: {A7, 00, 00, 01, level}.
///  * Info: send {10}, read a 64-byte input report; byte 56 is the layout variant.
///  * The keyboard returns to its stored lighting a few seconds after the last
///    color packet, so colors must be resent continuously (every ~50 ms).
final class AlloyOriginsCore {
    static let ledSlots = 94
    let hid: HIDDevice
    var frame = [RGB](repeating: .black, count: ledSlots)

    init() throws {
        if let d = try? HIDDevice(vendor: 0x0951, product: 0x16E6, usagePage: 0xFF13, usage: 1, label: "HyperX Alloy Origins Core") {
            hid = d
        } else {
            hid = try HIDDevice(vendor: 0x03F0, product: 0x098F, usagePage: 0xFF13, usage: 1, label: "HyperX Alloy Origins Core")
        }
    }

    private func send(_ payload: [UInt8]) throws {
        var p = payload
        p += [UInt8](repeating: 0, count: max(0, 64 - p.count))
        try hid.setReport(kIOHIDReportTypeOutput, reportID: 0, Array(p.prefix(64)))
    }

    func info() throws -> (variant: UInt8, product: String, raw: [UInt8]) {
        hid.clearInput()
        try send([0x10])
        // Color-packet acknowledgements (0xA2) can arrive first; skip to the 0x10 reply.
        let deadline = Date().addingTimeInterval(1.5)
        var reply: [UInt8]?
        while reply == nil, Date() < deadline, let r = hid.readInput(timeout: deadline.timeIntervalSinceNow) {
            if r.first == 0x10 { reply = r }
        }
        guard let r = reply else { throw HIDError.timeout("keyboard info reply") }
        let product = r.count > 33 ? String(bytes: r[8...33].filter { $0 >= 0x20 && $0 < 0x7F }, encoding: .ascii) ?? "" : ""
        return (r.count > 56 ? r[56] : 0, product, r)
    }

    func setBrightness(_ level: UInt8) throws {
        try send([0xA7, 0x00, 0x00, 0x01, level])
    }

    func fill(_ c: RGB) { frame = [RGB](repeating: c, count: Self.ledSlots) }

    func set(_ index: Int, _ c: RGB) { if frame.indices.contains(index) { frame[index] = c } }

    /// Sends the current frame (all 94 slots).
    func push() throws {
        var buf = [UInt8](repeating: 0, count: 380)
        for (i, c) in frame.enumerated() {
            let pos = (i / 12) * 48 + ((i / 6) & 1) * 8 + i % 6
            buf[pos] = c.g
            buf[pos + 16] = c.r
            buf[pos + 32] = c.b
        }
        var sent = 0, seq: UInt8 = 0
        while sent < buf.count {
            let n = min(60, buf.count - sent)
            try send([0xA2, seq, 0x00, UInt8(n)] + buf[sent..<sent + n])
            sent += n
            seq += 1
        }
    }

    /// Keeps the lighting alive until `seconds` pass or Ctrl-C.
    /// `render` may change `frame` each tick (for animations); return false to stop.
    func run(seconds: Double?, fps: Double = 30, render: ((Double) -> Bool)? = nil) throws {
        let start = Date()
        let tick = 1.0 / fps
        while !Interrupt.requested {
            let t = Date().timeIntervalSince(start)
            if let seconds, t >= seconds { break }
            if let render, !render(t) { break }
            try push()
            CFRunLoopRunInMode(.defaultMode, tick, true)
        }
    }
}

/// One physical key: its LED slot and its position on an ANSI TKL board,
/// in key units (1u = one standard key), measured from the top-left.
struct KeyCap {
    let name: String
    let index: Int
    let x: Double, y: Double, w: Double
    var cx: Double { x + w / 2 }
    var cy: Double { y + 0.5 }
}

/// Key name -> LED slot for the ANSI US layout. Slot values come from OpenRGB's
/// table. Slots 34 and 77 are ISO-only (no key on ANSI boards). Checked on
/// hardware: z, m, ., /, enter, rshift.
enum KeyMap {
    static let width = 18.25, height = 6.5

    private enum T { case key(String, Int, Double = 1); case gap(Double) }

    private static let spec: [(Double, [T])] = [
        (0, [.key("esc", 0), .gap(1), .key("f1", 1), .key("f2", 2), .key("f3", 3), .key("f4", 4), .gap(0.5),
             .key("f5", 5), .key("f6", 6), .key("f7", 7), .key("f8", 48), .gap(0.5),
             .key("f9", 49), .key("f10", 50), .key("f11", 51), .key("f12", 52), .gap(0.25),
             .key("prtsc", 53), .key("scrlk", 54), .key("pause", 55)]),
        (1.5, [.key("`", 8), .key("1", 9), .key("2", 10), .key("3", 11), .key("4", 12), .key("5", 13),
               .key("6", 14), .key("7", 15), .key("8", 16), .key("9", 56), .key("0", 57), .key("-", 58),
               .key("=", 59), .key("backspace", 60, 2), .gap(0.25),
               .key("insert", 61), .key("home", 62), .key("pgup", 63)]),
        (2.5, [.key("tab", 17, 1.5), .key("q", 18), .key("w", 19), .key("e", 20), .key("r", 21), .key("t", 22),
               .key("y", 23), .key("u", 24), .key("i", 64), .key("o", 65), .key("p", 66), .key("[", 67),
               .key("]", 68), .key("\\", 69, 1.5), .gap(0.25),
               .key("delete", 70), .key("end", 71), .key("pgdn", 72)]),
        (3.5, [.key("caps", 25, 1.75), .key("a", 26), .key("s", 27), .key("d", 28), .key("f", 29), .key("g", 30),
               .key("h", 31), .key("j", 32), .key("k", 73), .key("l", 74), .key(";", 75), .key("'", 76),
               .key("enter", 78, 2.25)]),
        (4.5, [.key("lshift", 33, 2.25), .key("z", 35), .key("x", 36), .key("c", 37), .key("v", 38), .key("b", 39),
               .key("n", 40), .key("m", 79), .key(",", 80), .key(".", 81), .key("/", 82),
               .key("rshift", 84, 2.75), .gap(1.25), .key("up", 85)]),
        (5.5, [.key("lctrl", 41, 1.25), .key("lwin", 42, 1.25), .key("lalt", 43, 1.25), .key("space", 45, 6.25),
               .key("ralt", 86, 1.25), .key("fn", 87, 1.25), .key("menu", 88, 1.25), .key("rctrl", 89, 1.25),
               .gap(0.25), .key("left", 90), .key("down", 91), .key("right", 92)]),
    ]

    static let entries: [KeyCap] = spec.flatMap { y, row -> [KeyCap] in
        var x = 0.0
        var out: [KeyCap] = []
        for t in row {
            switch t {
            case .gap(let g): x += g
            case .key(let n, let i, let w): out.append(KeyCap(name: n, index: i, x: x, y: y, w: w)); x += w
            }
        }
        return out
    }

    static let aliases: [String: String] = [
        "escape": "esc", "grave": "`", "tilde": "`", "minus": "-", "equals": "=", "bksp": "backspace",
        "ins": "insert", "del": "delete", "pageup": "pgup", "pagedown": "pgdn", "lbracket": "[", "rbracket": "]",
        "backslash": "\\", "capslock": "caps", "semicolon": ";", "quote": "'", "return": "enter",
        "shift": "lshift", "comma": ",", "period": ".", "slash": "/", "ctrl": "lctrl", "win": "lwin", "cmd": "lwin",
        "alt": "lalt", "option": "lalt", "spacebar": "space", "printscreen": "prtsc", "scrolllock": "scrlk",
    ]

    static func index(of name: String) -> Int? {
        let n = name.lowercased()
        // "#83" addresses a raw LED slot.
        if n.hasPrefix("#"), let slot = Int(n.dropFirst()), (0..<AlloyOriginsCore.ledSlots).contains(slot) { return slot }
        let key = aliases[n] ?? n
        return entries.first { $0.name == key }?.index
    }

    static func name(of index: Int) -> String? { entries.first { $0.index == index }?.name }

    /// USB HID keyboard usage (page 7) -> key name, for typing-reactive effects.
    static let hidUsage: [Int: String] = {
        var m: [Int: String] = [:]
        for (i, c) in "abcdefghijklmnopqrstuvwxyz".enumerated() { m[0x04 + i] = String(c) }
        for (i, c) in "1234567890".enumerated() { m[0x1E + i] = String(c) }
        for i in 0..<12 { m[0x3A + i] = "f\(i + 1)" }
        let rest: [Int: String] = [
            0x28: "enter", 0x29: "esc", 0x2A: "backspace", 0x2B: "tab", 0x2C: "space", 0x2D: "-", 0x2E: "=",
            0x2F: "[", 0x30: "]", 0x31: "\\", 0x33: ";", 0x34: "'", 0x35: "`", 0x36: ",", 0x37: ".", 0x38: "/",
            0x39: "caps", 0x46: "prtsc", 0x47: "scrlk", 0x48: "pause", 0x49: "insert", 0x4A: "home", 0x4B: "pgup",
            0x4C: "delete", 0x4D: "end", 0x4E: "pgdn", 0x4F: "right", 0x50: "left", 0x51: "down", 0x52: "up",
            0x65: "menu", 0xE0: "lctrl", 0xE1: "lshift", 0xE2: "lalt", 0xE3: "lwin", 0xE4: "rctrl",
            0xE5: "rshift", 0xE6: "ralt", 0xE7: "lwin",
        ]
        m.merge(rest) { a, _ in a }
        return m
    }()
}
