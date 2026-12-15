import Foundation

// MARK: - Building blocks

/// What a layer draws. Each pattern gives every key a strength (0...1) and a
/// position in the palette (0...1); the palette turns that into a color.
enum Pattern: String, Codable, CaseIterable, Identifiable {
    case solid, gradient, wave, breathing, spectrum, aurora, plasma, spiral
    case starlight, sparkle, rain, fire, scanner, heartbeat, checker, strobe
    case reactive, ripple
    var id: String { rawValue }

    var title: String {
        switch self {
        case .solid: "Solid"; case .gradient: "Gradient"; case .wave: "Wave"; case .breathing: "Breathing"
        case .spectrum: "Spectrum"; case .aurora: "Aurora"; case .plasma: "Plasma"; case .spiral: "Spiral"
        case .starlight: "Starlight"; case .sparkle: "Sparkle"; case .rain: "Rain"; case .fire: "Fire"
        case .scanner: "Scanner"; case .heartbeat: "Heartbeat"; case .checker: "Checker"; case .strobe: "Strobe"
        case .reactive: "Reactive"; case .ripple: "Ripple"
        }
    }
    var symbol: String {
        switch self {
        case .solid: "circle.fill"; case .gradient: "paintpalette.fill"; case .wave: "water.waves"
        case .breathing: "lungs.fill"; case .spectrum: "rainbow"; case .aurora: "sparkles"; case .plasma: "drop.fill"
        case .spiral: "hurricane"; case .starlight: "star.fill"; case .sparkle: "sparkle"; case .rain: "cloud.rain.fill"
        case .fire: "flame.fill"; case .scanner: "arrow.left.and.right"; case .heartbeat: "heart.fill"
        case .checker: "checkerboard.rectangle"; case .strobe: "light.beacon.max.fill"
        case .reactive: "hand.tap.fill"; case .ripple: "dot.radiowaves.left.and.right"
        }
    }
    var usesDirection: Bool { self == .wave || self == .gradient }
    var usesDensity: Bool { self == .starlight || self == .sparkle || self == .rain }
    var usesScale: Bool { [.gradient, .wave, .aurora, .plasma, .spiral, .fire].contains(self) }
    var needsTyping: Bool { self == .reactive || self == .ripple }
}

/// Where a layer's colors come from.
enum Palette: String, Codable, CaseIterable, Identifiable {
    case custom, single, rainbow, sunset, ocean, forest, synthwave, ember, ice, candy, mono
    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: "Two colors"; case .single: "One color"; case .rainbow: "Rainbow"; case .sunset: "Sunset"
        case .ocean: "Ocean"; case .forest: "Forest"; case .synthwave: "Synthwave"; case .ember: "Ember"
        case .ice: "Ice"; case .candy: "Candy"; case .mono: "White"
        }
    }
    var usesColors: Int { self == .custom ? 2 : (self == .single ? 1 : 0) }

    private static func hex(_ s: [String]) -> [RGB] { s.map { try! RGB(parsing: $0) } }
    var stops: [RGB] {
        switch self {
        case .custom, .single, .rainbow: []
        case .sunset: Self.hex(["ff9f1c", "ff5e3a", "ff2a68", "8a2be2"])
        case .ocean: Self.hex(["002a5c", "0077b6", "00b4d8", "90e0ef"])
        case .forest: Self.hex(["0b3d0b", "2d6a4f", "52b788", "b7e4c7"])
        case .synthwave: Self.hex(["ff00c8", "7a00ff", "00e5ff"])
        case .ember: Self.hex(["fff1a0", "ffc400", "ff6a00", "ff1e00", "5a0000"])
        case .ice: Self.hex(["ffffff", "a0e9ff", "3aa0ff", "0040ff"])
        case .candy: Self.hex(["ff7eb9", "ff65a3", "7afcff", "feff9c"])
        case .mono: Self.hex(["ffffff"])
        }
    }

    /// Color at palette position p (wraps around, except Ember, which runs hot to dark).
    func color(_ p: Double, _ c1: RGB, _ c2: RGB) -> RGB {
        switch self {
        case .single: return c1
        case .custom: return c1.mixed(c2, 0.5 - 0.5 * cos(2 * .pi * p))
        case .rainbow: return RGB.hue(p)
        default:
            let s = stops
            guard s.count > 1 else { return s.first ?? c1 }
            if self == .ember {
                let x = max(0, min(1, p)) * Double(s.count - 1)
                let i = min(s.count - 2, Int(x))
                return s[i].mixed(s[i + 1], x - Double(i))
            }
            let w = p - floor(p)
            let x = w * Double(s.count)
            let i = Int(x) % s.count
            return s[i].mixed(s[(i + 1) % s.count], x - floor(x))
        }
    }
}

/// Which keys a layer lights.
enum Region: String, Codable, CaseIterable, Identifiable {
    case all, letters, numbers, function, wasd, arrows, navigation, modifiers, space, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All keys"; case .letters: "Letters"; case .numbers: "Number row"; case .function: "F-row"
        case .wasd: "WASD"; case .arrows: "Arrows"; case .navigation: "Nav cluster"; case .modifiers: "Modifiers"
        case .space: "Spacebar"; case .custom: "Picked keys"
        }
    }
    func contains(_ name: String, custom: Set<String>) -> Bool {
        switch self {
        case .all: return true
        case .letters: return name.count == 1 && name.first!.isLetter
        case .numbers: return ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=", "backspace"].contains(name)
        case .function: return name == "esc" || (name.hasPrefix("f") && Int(name.dropFirst()) != nil)
        case .wasd: return ["w", "a", "s", "d"].contains(name)
        case .arrows: return ["up", "down", "left", "right"].contains(name)
        case .navigation: return ["prtsc", "scrlk", "pause", "insert", "home", "pgup", "delete", "end", "pgdn",
                                  "up", "down", "left", "right"].contains(name)
        case .modifiers: return ["tab", "caps", "lshift", "rshift", "lctrl", "rctrl", "lwin", "lalt", "ralt",
                                 "fn", "menu", "enter", "backspace", "space"].contains(name)
        case .space: return name == "space"
        case .custom: return custom.contains(name)
        }
    }
}

enum Blend: String, Codable, CaseIterable, Identifiable {
    case normal, add, screen, multiply, lighten
    var id: String { rawValue }
    var title: String {
        switch self { case .normal: "Normal"; case .add: "Add"; case .screen: "Screen"; case .multiply: "Multiply"; case .lighten: "Lighten" }
    }
}

struct Layer: Codable, Equatable, Identifiable {
    var id = UUID()
    var enabled = true
    var pattern: Pattern = .wave
    var palette: Palette = .rainbow
    var color1 = RGB(r: 255, g: 0, b: 200)
    var color2 = RGB(r: 0, g: 220, b: 255)
    var region: Region = .all
    var keys = ""                  // for .custom region, "w,a,s,d"
    var blend: Blend = .normal
    var opacity = 1.0
    var speed = 0.6
    var scale = 1.0
    var direction: WaveDirection = .right
    var density = 0.25

    var keySet: Set<String> { Set(keys.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)) }
}

extension Layer {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        var l = Layer()
        l.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? l.id
        l.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? l.enabled
        l.pattern = (try? c.decodeIfPresent(Pattern.self, forKey: .pattern)) ?? l.pattern
        l.palette = (try? c.decodeIfPresent(Palette.self, forKey: .palette)) ?? l.palette
        l.color1 = try c.decodeIfPresent(RGB.self, forKey: .color1) ?? l.color1
        l.color2 = try c.decodeIfPresent(RGB.self, forKey: .color2) ?? l.color2
        l.region = (try? c.decodeIfPresent(Region.self, forKey: .region)) ?? l.region
        l.keys = try c.decodeIfPresent(String.self, forKey: .keys) ?? l.keys
        l.blend = (try? c.decodeIfPresent(Blend.self, forKey: .blend)) ?? l.blend
        l.opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? l.opacity
        l.speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? l.speed
        l.scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? l.scale
        l.direction = (try? c.decodeIfPresent(WaveDirection.self, forKey: .direction)) ?? l.direction
        l.density = try c.decodeIfPresent(Double.self, forKey: .density) ?? l.density
        self = l
    }
}

// MARK: - Presets

struct LayerPreset: Identifiable {
    let name: String
    let layers: [Layer]
    var id: String { name }

    static func L(_ p: Pattern, _ pal: Palette, _ c1: String = "ff00c8", _ c2: String = "00e5ff",
                  region: Region = .all, keys: String = "", blend: Blend = .normal, opacity: Double = 1,
                  speed: Double = 0.6, scale: Double = 1, dir: WaveDirection = .right, density: Double = 0.25) -> Layer {
        Layer(pattern: p, palette: pal, color1: try! RGB(parsing: c1), color2: try! RGB(parsing: c2), region: region,
              keys: keys, blend: blend, opacity: opacity, speed: speed, scale: scale, direction: dir, density: density)
    }

    static let all: [LayerPreset] = [
        LayerPreset(name: "Synthwave", layers: [
            L(.wave, .synthwave, speed: 0.35, scale: 0.8, dir: .right),
            L(.scanner, .mono, blend: .screen, opacity: 0.55, speed: 0.6),
        ]),
        LayerPreset(name: "Campfire", layers: [
            L(.fire, .ember, speed: 0.8, scale: 1),
            L(.sparkle, .ember, blend: .add, opacity: 0.6, speed: 1.2, density: 0.08),
        ]),
        LayerPreset(name: "Deep Ocean", layers: [
            L(.aurora, .ocean, speed: 0.3, scale: 1.2),
            L(.rain, .ice, blend: .screen, opacity: 0.8, speed: 0.5, density: 0.35),
        ]),
        LayerPreset(name: "Matrix", layers: [
            L(.solid, .single, "001a00", opacity: 1),
            L(.rain, .single, "00ff41", blend: .lighten, speed: 0.7, density: 0.55),
        ]),
        LayerPreset(name: "Northern Lights", layers: [
            L(.aurora, .forest, speed: 0.25, scale: 0.8),
            L(.plasma, .synthwave, blend: .screen, opacity: 0.45, speed: 0.2, scale: 0.7),
            L(.starlight, .mono, blend: .add, opacity: 0.7, speed: 0.4, density: 0.06),
        ]),
        LayerPreset(name: "Gamer Focus", layers: [
            L(.aurora, .synthwave, opacity: 0.35, speed: 0.2),
            L(.breathing, .single, "ff1e1e", region: .wasd, speed: 0.8),
            L(.solid, .single, "ffffff", region: .arrows),
            L(.solid, .single, "ffb000", region: .custom, keys: "space,lshift,lctrl,e,r,q,f"),
        ]),
        LayerPreset(name: "Typing Fireworks", layers: [
            L(.plasma, .sunset, opacity: 0.25, speed: 0.2),
            L(.ripple, .rainbow, blend: .add, speed: 0.8),
            L(.reactive, .mono, blend: .lighten, speed: 0.9),
        ]),
        LayerPreset(name: "Police", layers: [
            L(.checker, .custom, "ff0000", "0033ff", speed: 0.8),
            L(.strobe, .mono, region: .function, blend: .add, opacity: 0.8, speed: 0.6),
        ]),
        LayerPreset(name: "Heartbeat", layers: [
            L(.solid, .single, "200008"),
            L(.heartbeat, .single, "ff1040", blend: .lighten, speed: 0.6),
        ]),
        LayerPreset(name: "Candy Spiral", layers: [
            L(.spiral, .candy, speed: 0.4, scale: 1),
            L(.sparkle, .mono, blend: .add, opacity: 0.5, speed: 1, density: 0.05),
        ]),
    ]
}

// MARK: - Rendering

enum LayerRenderer {
    static let byIndex: [Int: KeyCap] = Dictionary(KeyMap.entries.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })

    /// Strength (0...1) and palette position for one key.
    static func sample(_ l: Layer, _ k: KeyCap, t: Double, presses: [KeyPress]) -> (Double, Double) {
        let sp = l.speed, sc = max(0.1, l.scale)
        let W = KeyMap.width, H = KeyMap.height
        let cx = k.cx, cy = k.cy
        switch l.pattern {
        case .solid:
            return (1, 0)
        case .gradient:
            return (1, pos(k, l.direction) * sc)
        case .wave:
            return (1, pos(k, l.direction) * sc - t * sp * 0.4)
        case .breathing:
            let cycle = t * sp / 2
            return (0.04 + 0.96 * (0.5 - 0.5 * cos(2 * .pi * cycle)), floor(cycle) * 0.17)
        case .spectrum:
            return (1, t * sp * 0.15)
        case .aurora:
            let v = 0.5 + 0.25 * sin(cx * 0.33 / sc + t * sp * 1.1) + 0.25 * cos(cy * 0.9 / sc - cx * 0.12 - t * sp * 0.7)
            return (1, v * 0.6 + t * sp * 0.02)
        case .plasma:
            let x = cx / sc, y = cy / sc
            let v = sin(x * 0.55 + t * sp * 1.3) + sin(y * 0.9 - t * sp * 0.9)
                + sin((x + y) * 0.35 + t * sp * 0.7) + sin(((x - 9) * (x - 9) + (y - 3) * (y - 3)).squareRoot() * 0.6 - t * sp * 1.5)
            return (1, v / 8 + 0.5)
        case .spiral:
            let dx = cx - W / 2, dy = (cy - H / 2) * 1.3
            let a = atan2(dy, dx) / (2 * .pi)
            return (1, a + (dx * dx + dy * dy).squareRoot() * 0.05 / sc - t * sp * 0.35)
        case .starlight, .sparkle:
            let fast = l.pattern == .sparkle
            let rate = (fast ? 1.6 : 0.35) + sp * (fast ? 2.4 : 0.9)
            let seed = hash(k.index, fast ? 13 : 7)
            let f0 = t * rate + seed
            let n = floor(f0), f = f0 - n
            guard hash(k.index, Int(n)) < l.density else { return (0, 0) }
            let glow = fast ? pow(max(0, 1 - f), 3) : pow(sin(.pi * f), 2)
            return (glow, hash(k.index, Int(n) &+ 99))
        case .rain:
            let col = Int(floor(cx * 1.0))
            guard hash(col, 3) < 0.25 + l.density else { return (0, 0) }
            let speed = 0.45 + sp * 0.9 + hash(col, 5) * 0.4
            let head = (t * speed + hash(col, 11)).truncatingRemainder(dividingBy: 1) * (H + 3) - 1
            let d = head - cy
            guard d >= 0 else { return (0, 0) }
            return (max(0, 1 - d / 2.6), hash(col, 17))
        case .fire:
            let h = cy / H
            let n = 0.5 + 0.25 * sin(cx * 1.3 / sc + t * sp * 6.1) + 0.25 * sin(cx * 0.47 / sc - t * sp * 4.3 + cy)
            let flick = 0.5 + 0.5 * sin(t * sp * 11 + hash(k.index, 1) * 6.28)
            let heat = max(0, min(1, pow(h, 1.4) * 1.25 + (n - 0.5) * 0.55 + flick * 0.12 - 0.12))
            return (pow(heat, 0.8), 1 - heat)
        case .scanner:
            let p = (0.5 - 0.5 * cos(t * sp * 2.2)) * (W + 1) - 0.5
            let d = abs(cx - p)
            return (pow(max(0, 1 - d / 2.4), 2), 0)
        case .heartbeat:
            let dx = cx - W / 2, dy = (cy - H / 2) * 1.3
            let ph = (t * sp * 0.9 - (dx * dx + dy * dy).squareRoot() * 0.012).truncatingRemainder(dividingBy: 1)
            let p = ph < 0 ? ph + 1 : ph
            let v = exp(-pow((p - 0.08) / 0.045, 2)) + 0.65 * exp(-pow((p - 0.28) / 0.06, 2))
            return (min(1, v), 0)
        case .checker:
            let ix = Int(floor(cx)), iy = Int(floor(cy))
            let flip = Int(floor(t * sp * 2.5))
            return (1, Double((ix + iy + flip) & 1) * 0.5)
        case .strobe:
            return ((t * sp * 4).truncatingRemainder(dividingBy: 1) < 0.25 ? 1 : 0, 0)
        case .reactive:
            let fade = 0.35 + 1.2 / max(sp, 0.1)
            var best = 0.0, at = 0.0
            for p in presses where p.index == k.index {
                let a = t - p.time
                guard a >= 0, a < fade else { continue }
                let v = 1 - a / fade
                if v > best { best = v; at = p.time * 0.37 }
            }
            return (best, at)
        case .ripple:
            var best = 0.0, at = 0.0
            for p in presses {
                guard let o = byIndex[p.index] else { continue }
                let a = t - p.time
                guard a >= 0, a < 2.5 else { continue }
                let r = a * (4 + sp * 10)
                let dx = cx - o.cx, dy = (cy - o.cy) * 1.1
                let d = (dx * dx + dy * dy).squareRoot()
                let v = max(0, 1 - abs(d - r) / 1.3) * max(0, 1 - a / 2.5)
                if v > best { best = v; at = d / 14 + p.time * 0.23 }
            }
            return (best, at)
        }
    }

    /// All layers composited, bottom first.
    static func render(_ layers: [Layer], t: Double, presses: [KeyPress], into out: inout [RGB]) {
        var acc = [(Double, Double, Double)](repeating: (0, 0, 0), count: out.count)
        for l in layers where l.enabled && l.opacity > 0 {
            let keys = l.keySet
            for k in KeyMap.entries where l.region.contains(k.name, custom: keys) {
                let (v, p) = sample(l, k, t: t, presses: presses)
                let a = max(0, min(1, v)) * l.opacity
                guard a > 0.001 || l.blend == .multiply else { continue }
                let c = l.palette.color(p, l.color1, l.color2)
                let s = (Double(c.r) / 255, Double(c.g) / 255, Double(c.b) / 255)
                guard acc.indices.contains(k.index) else { continue }
                acc[k.index] = blend(acc[k.index], s, a, l.blend)
            }
        }
        for k in KeyMap.entries where acc.indices.contains(k.index) {
            let i = k.index, c = acc[i]
            out[i] = RGB(r: UInt8(max(0, min(1, c.0)) * 255), g: UInt8(max(0, min(1, c.1)) * 255), b: UInt8(max(0, min(1, c.2)) * 255))
        }
    }

    private static func blend(_ d: (Double, Double, Double), _ s: (Double, Double, Double), _ a: Double, _ m: Blend) -> (Double, Double, Double) {
        func f(_ x: Double, _ y: Double) -> Double {
            let r: Double
            switch m {
            case .normal: r = y
            case .add: r = min(1, x + y)
            case .screen: r = 1 - (1 - x) * (1 - y)
            case .multiply: r = x * y
            case .lighten: r = max(x, y)
            }
            return x + (r - x) * a
        }
        return (f(d.0, s.0), f(d.1, s.1), f(d.2, s.2))
    }

    static func pos(_ k: KeyCap, _ d: WaveDirection) -> Double {
        let px = k.cx / KeyMap.width, py = k.cy / KeyMap.height
        switch d {
        case .right: return px
        case .left: return 1 - px
        case .down: return py
        case .up: return 1 - py
        case .outward:
            let dx = (k.cx - KeyMap.width / 2) / KeyMap.width, dy = (k.cy - KeyMap.height / 2) / KeyMap.width
            return (dx * dx + dy * dy).squareRoot() * 1.6
        }
    }

    static func hash(_ a: Int, _ b: Int) -> Double {
        var x = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663))
        x ^= x >> 33; x &*= 0xff51afd7ed558ccd; x ^= x >> 33; x &*= 0xc4ceb9fe1a85ec53; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }
}
