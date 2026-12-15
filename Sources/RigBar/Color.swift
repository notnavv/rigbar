import Foundation

struct RGB: Equatable, Codable, Hashable {
    var r: UInt8, g: UInt8, b: UInt8
    static let black = RGB(r: 0, g: 0, b: 0)

    static let named: [String: RGB] = [
        "off": .black, "black": .black,
        "white": RGB(r: 255, g: 255, b: 255),
        "red": RGB(r: 255, g: 0, b: 0),
        "green": RGB(r: 0, g: 255, b: 0),
        "blue": RGB(r: 0, g: 0, b: 255),
        "cyan": RGB(r: 0, g: 255, b: 255),
        "magenta": RGB(r: 255, g: 0, b: 255),
        "purple": RGB(r: 128, g: 0, b: 255),
        "yellow": RGB(r: 255, g: 200, b: 0),
        "orange": RGB(r: 255, g: 80, b: 0),
        "pink": RGB(r: 255, g: 40, b: 120),
    ]

    init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }

    init(parsing s: String) throws {
        let t = s.lowercased().trimmingCharacters(in: .whitespaces)
        if let c = RGB.named[t] { self = c; return }
        let h = t.hasPrefix("#") ? String(t.dropFirst()) : t
        guard h.count == 6, let v = UInt32(h, radix: 16) else {
            throw HIDError.invalid("Bad color '\(s)'. Use a hex value like ff8800 or a name: \(RGB.named.keys.sorted().joined(separator: ", "))")
        }
        self.init(r: UInt8(v >> 16 & 0xFF), g: UInt8(v >> 8 & 0xFF), b: UInt8(v & 0xFF))
    }

    var hexString: String { String(format: "%02x%02x%02x", r, g, b) }

    /// h in 0..<1, full saturation and value.
    static func hue(_ h: Double) -> RGB {
        let x = (h - floor(h)) * 6
        let i = Int(x), f = x - Double(i)
        let q = UInt8((1 - f) * 255), t = UInt8(f * 255)
        switch i {
        case 0: return RGB(r: 255, g: t, b: 0)
        case 1: return RGB(r: q, g: 255, b: 0)
        case 2: return RGB(r: 0, g: 255, b: t)
        case 3: return RGB(r: 0, g: q, b: 255)
        case 4: return RGB(r: t, g: 0, b: 255)
        default: return RGB(r: 255, g: 0, b: q)
        }
    }
}

extension RGB {
    func scaled(_ f: Double) -> RGB {
        let k = max(0, min(1, f))
        return RGB(r: UInt8(Double(r) * k), g: UInt8(Double(g) * k), b: UInt8(Double(b) * k))
    }
}
