import Foundation
import IOKit.hid

// MARK: - Settings

extension KBEffect {
    /// Effects whose colors don't change over time.
    var isStatic: Bool { self == .solid || self == .gradient || self == .off }
    /// Effects drawn by the layer engine.
    var pattern: Pattern? {
        switch self {
        case .plasma: .plasma; case .spiral: .spiral; case .fire: .fire; case .rain: .rain
        case .scanner: .scanner; case .heartbeat: .heartbeat
        default: nil
        }
    }
}

enum KBEffect: String, Codable, CaseIterable, Identifiable {
    case hardware, off, solid, breathing, spectrum, wave, gradient, aurora, plasma, spiral, fire, rain, scanner, heartbeat, starlight, reactive, ripple, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hardware: "Onboard"
        case .off: "Off"
        case .solid: "Solid"
        case .breathing: "Breathing"
        case .spectrum: "Spectrum"
        case .wave: "Wave"
        case .gradient: "Gradient"
        case .aurora: "Aurora"
        case .starlight: "Starlight"
        case .reactive: "Reactive"
        case .ripple: "Ripple"
        case .plasma: "Plasma"
        case .spiral: "Spiral"
        case .fire: "Fire"
        case .rain: "Rain"
        case .scanner: "Scanner"
        case .heartbeat: "Heartbeat"
        case .custom: "Custom"
        }
    }

    var symbol: String {
        switch self {
        case .hardware: "memorychip"
        case .off: "lightbulb.slash"
        case .solid: "circle.fill"
        case .breathing: "lungs.fill"
        case .spectrum: "rainbow"
        case .wave: "water.waves"
        case .gradient: "paintpalette.fill"
        case .aurora: "sparkles"
        case .starlight: "star.fill"
        case .reactive: "hand.tap.fill"
        case .ripple: "dot.radiowaves.left.and.right"
        case .plasma: "drop.fill"
        case .spiral: "hurricane"
        case .fire: "flame.fill"
        case .rain: "cloud.rain.fill"
        case .scanner: "arrow.left.and.right"
        case .heartbeat: "heart.fill"
        case .custom: "square.3.layers.3d"
        }
    }

    var subtitle: String {
        switch self {
        case .hardware: "Use the lighting stored on the keyboard."
        case .off: "Every key dark while RigBar is running."
        case .solid: "One color across every key."
        case .breathing: "Slowly fades in and out."
        case .spectrum: "The whole board cycles through the rainbow."
        case .wave: "Color sweeps across the board."
        case .gradient: "A still blend between two colors."
        case .aurora: "Soft, drifting color fields."
        case .starlight: "Keys twinkle on at random."
        case .reactive: "Keys light up as you type."
        case .ripple: "Rings spread out from each key you press."
        case .plasma: "Liquid color that folds into itself."
        case .spiral: "A pinwheel turning around the board."
        case .fire: "Flames rising from the bottom row."
        case .rain: "Drops falling down the columns."
        case .scanner: "A beam sweeping side to side."
        case .heartbeat: "A double pulse spreading from the center."
        case .custom: "Stack your own layers, or start from a preset."
        }
    }

    var usesColors: Int {
        switch self {
        case .solid, .breathing, .reactive, .ripple, .rain, .scanner, .heartbeat: 1
        case .wave, .gradient, .aurora, .starlight, .plasma, .spiral: 2
        case .hardware, .off, .spectrum, .fire, .custom: 0
        }
    }
    var usesRainbow: Bool { [.breathing, .wave, .aurora, .starlight, .reactive, .ripple, .plasma, .spiral, .rain, .scanner].contains(self) }
    var usesSpeed: Bool { ![.hardware, .off, .solid, .gradient, .custom].contains(self) }
    var usesDirection: Bool { self == .wave || self == .gradient }
    var usesDensity: Bool { self == .starlight || self == .rain }
    var usesBackground: Bool { [.starlight, .reactive, .ripple, .rain, .scanner, .heartbeat].contains(self) }
    var needsTyping: Bool { self == .reactive || self == .ripple }
}

enum WaveDirection: String, Codable, CaseIterable, Identifiable {
    case right, left, down, up, outward
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .right: "arrow.right"; case .left: "arrow.left"; case .down: "arrow.down"
        case .up: "arrow.up"; case .outward: "arrow.up.left.and.arrow.down.right"
        }
    }
}

struct KBSettings: Codable, Equatable {
    // New fields must have defaults: the decoder below fills in any that older saves lack.
    var effect: KBEffect = .wave
    var color = RGB(r: 128, g: 0, b: 255)
    var color2 = RGB(r: 0, g: 200, b: 255)
    var background = RGB(r: 8, g: 0, b: 20)
    var rainbow = true
    var brightness: Double = 1.0      // 0...1
    var speed: Double = 0.6           // 0.1...2
    var direction: WaveDirection = .right
    var density: Double = 0.25        // starlight: share of keys lit
    var highlightKeys: String = ""    // e.g. "w,a,s,d"
    var highlightColor = RGB(r: 255, g: 255, b: 255)
    var layers: [Layer] = LayerPreset.all[0].layers

    /// Whether the current lighting reacts to typing.
    var needsTyping: Bool {
        effect == .custom ? layers.contains { $0.enabled && $0.pattern.needsTyping } : effect.needsTyping
    }

    /// The layers a pattern-based effect draws, built from the simple settings.
    var effectLayers: [Layer] {
        if effect == .custom { return layers }
        guard let p = effect.pattern else { return [] }
        var l = Layer(pattern: p, color1: color, color2: color2, speed: speed, direction: direction, density: density)
        l.palette = p == .fire ? .ember : (effect.usesRainbow && rainbow ? .rainbow : (effect.usesColors >= 2 ? .custom : .single))
        guard effect.usesBackground else { return [l] }
        l.blend = .lighten
        return [Layer(pattern: .solid, palette: .single, color1: background), l]
    }

    static let defaultsKey = "keyboardSettings.v2"

    static func load() -> KBSettings {
        guard let d = UserDefaults.standard.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(KBSettings.self, from: d) else { return KBSettings() }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.defaultsKey) }
    }
}

// MARK: - Rendering

struct KeyPress { let index: Int; let time: Double }

/// Pure function of (settings, time, key presses) -> one color per LED slot.
/// Used both for the real keyboard and the on-screen preview.
enum EffectRenderer {
    static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private static let byIndex: [Int: KeyCap] = Dictionary(KeyMap.entries.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })

    static func frame(_ s: KBSettings, t: Double, presses: [KeyPress]) -> [RGB] {
        var out = [RGB](repeating: .black, count: AlloyOriginsCore.ledSlots)
        guard s.effect != .hardware, s.effect != .off else { return out }
        let sp = s.speed

        if s.effect == .custom || s.effect.pattern != nil {
            LayerRenderer.render(s.effectLayers, t: t, presses: presses, into: &out)
        } else {
            for k in KeyMap.entries {
                out[k.index] = color(for: k, s, t: t, sp: sp, presses: presses)
            }
        }
        for name in s.highlightKeys.split(whereSeparator: { $0 == "," || $0 == " " }) {
            if let idx = KeyMap.index(of: String(name)) { out[idx] = s.highlightColor }
        }
        return out.map { $0.scaled(s.brightness) }
    }

    private static func position(_ k: KeyCap, _ d: WaveDirection) -> Double {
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

    private static func color(for k: KeyCap, _ s: KBSettings, t: Double, sp: Double, presses: [KeyPress]) -> RGB {
        switch s.effect {
        case .hardware, .off, .custom, .plasma, .spiral, .fire, .rain, .scanner, .heartbeat:
            return .black

        case .solid:
            return s.color

        case .breathing:
            let cycle = t * sp / 2
            let phase = 0.5 - 0.5 * cos(2 * .pi * cycle)
            let base = s.rainbow ? RGB.hue(floor(cycle) * 0.17) : s.color
            return base.scaled(0.05 + 0.95 * phase)

        case .spectrum:
            return RGB.hue(t * sp * 0.15)

        case .wave:
            let v = position(k, s.direction) - t * sp * 0.4
            return s.rainbow ? RGB.hue(v) : s.color.mixed(s.color2, 0.5 + 0.5 * sin(2 * .pi * v))

        case .gradient:
            return s.color.mixed(s.color2, position(k, s.direction))

        case .aurora:
            let v = 0.5 + 0.25 * sin(k.cx * 0.33 + t * sp * 1.1) + 0.25 * cos(k.cy * 0.9 - k.cx * 0.12 - t * sp * 0.7)
            return s.rainbow ? RGB.hue(v * 0.45 + t * sp * 0.03) : s.color.mixed(s.color2, v)

        case .starlight:
            let rate = 0.35 + sp * 0.9
            let seed = hash(k.index, 7)
            let cycleF = t * rate + seed
            let n = floor(cycleF), f = cycleF - n
            guard hash(k.index, Int(n)) < s.density else { return s.background }
            let glow = pow(sin(.pi * f), 2)
            let pick = hash(k.index, Int(n) &+ 99)
            let c = s.rainbow ? RGB.hue(pick) : (pick < 0.5 ? s.color : s.color2)
            return s.background.mixed(c, glow)

        case .reactive:
            let fade = 0.35 + 1.2 / max(sp, 0.1)
            var best = 0.0, bestColor = s.color
            for p in presses where p.index == k.index {
                let a = t - p.time
                guard a >= 0, a < fade else { continue }
                let v = 1 - a / fade
                if v > best { best = v; bestColor = s.rainbow ? RGB.hue(p.time * 0.37) : s.color }
            }
            return s.background.mixed(bestColor, best)

        case .ripple:
            var best = 0.0, bestColor = s.color
            for p in presses {
                guard let origin = byIndex[p.index] else { continue }
                let a = t - p.time
                guard a >= 0, a < 2.5 else { continue }
                let radius = a * (4 + sp * 10)
                let dx = k.cx - origin.cx, dy = (k.cy - origin.cy) * 1.1
                let d = (dx * dx + dy * dy).squareRoot()
                let ring = max(0, 1 - abs(d - radius) / 1.3)
                let v = ring * max(0, 1 - a / 2.5)
                if v > best { best = v; bestColor = s.rainbow ? RGB.hue(d / 14 + p.time * 0.23) : s.color }
            }
            return s.background.mixed(bestColor, best)
        }
    }

    /// Deterministic pseudo-random number in 0..<1.
    private static func hash(_ a: Int, _ b: Int) -> Double {
        var x = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663))
        x ^= x >> 33; x &*= 0xff51afd7ed558ccd; x ^= x >> 33; x &*= 0xc4ceb9fe1a85ec53; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }
}

extension RGB {
    func mixed(_ o: RGB, _ f: Double) -> RGB {
        let k = max(0, min(1, f))
        func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Double(a) + (Double(b) - Double(a)) * k).rounded()) }
        return RGB(r: m(r, o.r), g: m(g, o.g), b: m(b, o.b))
    }
}

// MARK: - Typing input (for Reactive and Ripple)

/// Watches key presses on the Alloy Origins Core. Needs Input Monitoring.
final class KeyPressMonitor {
    static let shared = KeyPressMonitor()

    private let lock = NSLock()
    private var presses: [KeyPress] = []
    private var manager: IOHIDManager?

    var isRunning: Bool { manager != nil }

    func recent() -> [KeyPress] {
        lock.lock(); defer { lock.unlock() }
        let cutoff = EffectRenderer.now() - 3
        presses.removeAll { $0.time < cutoff }
        return presses
    }

    func record(_ index: Int) {
        lock.lock()
        presses.append(KeyPress(index: index, time: EffectRenderer.now()))
        if presses.count > 128 { presses.removeFirst(presses.count - 128) }
        lock.unlock()
    }

    /// Call on the main thread.
    func start() {
        guard manager == nil, Permissions.inputMonitoringGranted else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [[kIOHIDVendorIDKey: 0x0951, kIOHIDProductIDKey: 0x16E6],
                                        [kIOHIDVendorIDKey: 0x03F0, kIOHIDProductIDKey: 0x098F]]
        IOHIDManagerSetDeviceMatchingMultiple(m, matches as CFArray)
        IOHIDManagerSetInputValueMatching(m, [kIOHIDElementUsagePageKey: 0x07] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, value in
            guard let ctx else { return }
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == 0x07, IOHIDValueGetIntegerValue(value) == 1 else { return }
            let usage = Int(IOHIDElementGetUsage(element))
            guard let name = KeyMap.hidUsage[usage], let idx = KeyMap.index(of: name) else { return }
            Unmanaged<KeyPressMonitor>.fromOpaque(ctx).takeUnretainedValue().record(idx)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    func stop() {
        guard let m = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
    }
}

// MARK: - Engine

/// Owns the keyboard on a background thread and streams frames to it.
/// Reconnects by itself after unplugging or sleep. With "Onboard" it stops
/// sending, so the keyboard falls back to its stored lighting.
final class KeyboardEngine {
    private let lock = NSLock()
    private var _settings: KBSettings
    private var thread: Thread?
    private var lastStatus = ""

    /// Called on the main thread when the status text changes.
    var onStatus: ((String) -> Void)?

    init(settings: KBSettings) { _settings = settings }

    private var _away = false, _sleeping = false
    /// The Mac is locked, asleep or its displays are off: keep every key dark.
    var away: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _away }
        set { lock.lock(); _away = newValue; lock.unlock() }
    }
    /// The Mac is about to sleep, so streaming will stop. The keyboard would fall
    /// back to its stored rainbow, so its brightness is turned down until wake.
    var sleeping: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _sleeping }
        set { lock.lock(); _sleeping = newValue; lock.unlock() }
    }
    private static let dimmedKey = "keyboardDimmedForSleep"

    var settings: KBSettings {
        get { lock.lock(); defer { lock.unlock() }; return _settings }
        set { lock.lock(); _settings = newValue; lock.unlock() }
    }

    func start() {
        guard thread == nil else { return }
        let t = Thread { [weak self] in self?.loop() }
        t.name = "RigBar.keyboard"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
    }

    private func report(_ s: String) {
        guard s != lastStatus else { return }
        lastStatus = s
        DispatchQueue.main.async { [weak self] in self?.onStatus?(s) }
    }

    private func loop() {
        var kb: AlloyOriginsCore?
        var lastAttempt = Date.distantPast
        // Set if a previous run turned the brightness down for sleep and never restored it.
        var dimmed = UserDefaults.standard.bool(forKey: Self.dimmedKey)

        while true {
            let s = settings, away = away, sleeping = sleeping
            if s.effect == .hardware && !away && !dimmed {
                kb = nil
                report("Onboard lighting")
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }
            if kb == nil {
                if Date().timeIntervalSince(lastAttempt) < 2 { Thread.sleep(forTimeInterval: 0.1); continue }
                lastAttempt = Date()
                kb = try? AlloyOriginsCore()
                if kb == nil { report("Not connected"); continue }
            }
            guard let board = kb else { continue }

            if sleeping != dimmed, (try? board.setBrightness(sleeping ? 0 : 255)) != nil {
                dimmed = sleeping
                UserDefaults.standard.set(dimmed, forKey: Self.dimmedKey)
            }
            if s.effect == .hardware && !away && !dimmed { continue }   // brightness restored; hand back to onboard

            board.frame = away ? [RGB](repeating: .black, count: AlloyOriginsCore.ledSlots)
                               : EffectRenderer.frame(s, t: EffectRenderer.now(), presses: KeyPressMonitor.shared.recent())
            do {
                try board.push()
                report(away ? "Lights off (Mac away)" : "Connected")
            } catch {
                kb = nil
                report("Reconnecting…")
                continue
            }
            // Moving effects at 30 fps; still ones only need a keep-alive.
            Thread.sleep(forTimeInterval: away || s.effect.isStatic ? 0.1 : 1.0 / 30)
        }
    }
}

extension KBSettings {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        var s = KBSettings()
        s.effect = (try? c.decodeIfPresent(KBEffect.self, forKey: .effect)) ?? s.effect
        s.color = try c.decodeIfPresent(RGB.self, forKey: .color) ?? s.color
        s.color2 = try c.decodeIfPresent(RGB.self, forKey: .color2) ?? s.color2
        s.background = try c.decodeIfPresent(RGB.self, forKey: .background) ?? s.background
        s.rainbow = try c.decodeIfPresent(Bool.self, forKey: .rainbow) ?? s.rainbow
        s.brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? s.brightness
        s.speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? s.speed
        s.direction = (try? c.decodeIfPresent(WaveDirection.self, forKey: .direction)) ?? s.direction
        s.density = try c.decodeIfPresent(Double.self, forKey: .density) ?? s.density
        s.highlightKeys = try c.decodeIfPresent(String.self, forKey: .highlightKeys) ?? s.highlightKeys
        s.highlightColor = try c.decodeIfPresent(RGB.self, forKey: .highlightColor) ?? s.highlightColor
        s.layers = (try? c.decodeIfPresent([Layer].self, forKey: .layers)) ?? s.layers
        self = s
    }
}
