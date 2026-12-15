import Foundation

let usage = """
rigctl (RigBar CLI): control a HyperX Alloy Origins Core and a Glorious Model O from macOS

MOUSE (settings are saved on the mouse and stay after rigctl exits)
  rigctl mouse info                         DPI stages, lighting, lift-off, debounce, firmware
  rigctl mouse light <effect> [colors...]   effects: off static breathing breathing7 rainbow
         [--brightness 1-4] [--speed 1-3]            wave tail cycle rave strobe
         [--dir up|down]                    e.g. rigctl mouse light static ff3300
  rigctl mouse dpi 400,800,1600,3200        set 1-6 DPI stages
         [--colors red,green,blue,white] [--active N]
  rigctl mouse stage <N>                    switch to DPI stage N (1-based)
  rigctl mouse liftoff 2|3                  lift-off distance in mm
  rigctl mouse debounce <ms>                4-16, even numbers
  rigctl mouse backup <file>                save the mouse's settings to a file
  rigctl mouse restore <file>               write settings from a file back to the mouse
  rigctl mouse dump                         raw config bytes

KEYBOARD (software lighting: runs until Ctrl-C or --for seconds, then the
          keyboard returns to its own stored lighting)
  rigctl kb info                            layout variant and product string
  rigctl kb color <color> [--for S]         whole keyboard one color
  rigctl kb keys w,a,s,d=red space=blue [--base 101010] [--for S]
  rigctl kb index <n> <color> [--for S]     raw LED slot 0-93
  rigctl kb wave [--speed X] [--for S]      rainbow wave (software effect)
  rigctl kb sweep [--delay S]               light each slot in turn, to check the key map
  Add --brightness 0-100 to any kb lighting command.

Colors: hex like ff8800, or red green blue white cyan magenta purple yellow orange pink off
"""

struct Args {
    var positional: [String] = []
    var options: [String: String] = [:]

    init(_ raw: [String]) {
        var i = 0
        while i < raw.count {
            let a = raw[i]
            if a.hasPrefix("--") {
                let key = String(a.dropFirst(2))
                if i + 1 < raw.count, !raw[i + 1].hasPrefix("--") {
                    options[key] = raw[i + 1]; i += 2
                } else {
                    options[key] = ""; i += 1
                }
            } else {
                positional.append(a); i += 1
            }
        }
    }

    func int(_ key: String, default d: Int) throws -> Int {
        guard let s = options[key] else { return d }
        guard let v = Int(s) else { throw HIDError.invalid("--\(key) needs a number") }
        return v
    }

    func double(_ key: String) throws -> Double? {
        guard let s = options[key] else { return nil }
        guard let v = Double(s) else { throw HIDError.invalid("--\(key) needs a number") }
        return v
    }

    func arg(_ i: Int, _ what: String) throws -> String {
        guard i < positional.count else { throw HIDError.invalid("Missing \(what). Run `rigctl help`.") }
        return positional[i]
    }
}

// MARK: - Mouse

func describe(_ cfg: MouseConfig, mouse: GloriousModelO) {
    print("Glorious Model O (wired)")
    if let fw = try? mouse.firmware() { print("  firmware:   \(fw)") }
    print("  DPI stages: \(cfg.dpiCount)\(cfg.xyIndependent ? " (separate X/Y)" : "")")
    for i in 0..<max(cfg.dpiCount, 0) {
        let d = cfg.dpi(i)
        let on = cfg.enabledMask & (1 << UInt8(i)) == 0
        let dpiText = d.x == d.y ? "\(d.x)" : "\(d.x)x\(d.y)"
        print("    \(i == cfg.activeStage ? "▶" : " ") \(i + 1): \(dpiText) DPI, color \(cfg.dpiColor(i).hexString)\(on ? "" : " (disabled)")")
    }
    let eff = cfg.effect?.name ?? String(format: "unknown (0x%02x)", cfg.bytes[53])
    var extra = ""
    if cfg.effect == .static { extra = ", color \(cfg.staticColor.hexString), brightness \(cfg.bytes[56] >> 4)" }
    if cfg.effect == .breathing { extra = ", color \(cfg.breathingColor.hexString)" }
    print("  lighting:   \(eff)\(extra)")
    if let mm = cfg.liftOffMM { print("  lift-off:   \(mm) mm") }
    if let db = try? mouse.debounceMs() { print("  debounce:   \(db) ms") }
}

func runMouse(_ a: Args) throws {
    let sub = a.positional.count > 1 ? a.positional[1] : "info"
    let mouse = try GloriousModelO()
    var cfg = try mouse.readConfig()

    switch sub {
    case "info":
        describe(cfg, mouse: mouse)

    case "dump":
        for row in stride(from: 0, to: cfg.bytes.count, by: 16) {
            print(String(format: "%03x: ", row) + hex(cfg.bytes[row..<min(row + 16, cfg.bytes.count)]))
        }

    case "light":
        let name = try a.arg(2, "effect name")
        guard let effect = MouseEffect.named(name) else {
            throw HIDError.invalid("Unknown effect '\(name)'. Options: \(MouseEffect.allCases.map(\.name).joined(separator: " "))")
        }
        let colors = try a.positional.dropFirst(3).flatMap { $0.split(separator: ",") }.map { try RGB(parsing: String($0)) }
        try cfg.setLighting(effect, colors: colors,
                            brightness: try a.int("brightness", default: 4),
                            speed: try a.int("speed", default: 2),
                            direction: a.options["dir"] == "down" ? 0 : 1)
        try mouse.writeConfig(cfg)
        print("Mouse lighting set to \(effect.name).")

    case "dpi":
        let list = try a.arg(2, "DPI list like 400,800,1600").split(separator: ",").map { s -> Int in
            guard let v = Int(s.trimmingCharacters(in: .whitespaces)) else { throw HIDError.invalid("Bad DPI '\(s)'") }
            return v
        }
        let colors = try a.options["colors"].map { try $0.split(separator: ",").map { try RGB(parsing: String($0)) } }
        try cfg.setDPIs(list, colors: colors)
        if let active = a.options["active"] {
            guard let n = Int(active), (1...list.count).contains(n) else { throw HIDError.invalid("--active must be 1-\(list.count)") }
            cfg.activeStage = n - 1
        }
        try mouse.writeConfig(cfg)
        print("DPI stages set: \(list.map(String.init).joined(separator: ", ")); active stage \(cfg.activeStage + 1).")

    case "stage":
        guard let n = Int(try a.arg(2, "stage number")), (1...cfg.dpiCount).contains(n) else {
            throw HIDError.invalid("Stage must be 1-\(cfg.dpiCount)")
        }
        cfg.activeStage = n - 1
        try mouse.writeConfig(cfg)
        print("Active DPI stage: \(n) (\(cfg.dpi(n - 1).x) DPI).")

    case "liftoff":
        guard let mm = Int(try a.arg(2, "2 or 3")) else { throw HIDError.invalid("Use 2 or 3") }
        try cfg.setLiftOff(mm: mm)
        try mouse.writeConfig(cfg)
        print("Lift-off distance: \(mm) mm.")

    case "debounce":
        guard let ms = Int(try a.arg(2, "milliseconds")) else { throw HIDError.invalid("Give a number of ms") }
        try mouse.setDebounce(ms: ms)
        print("Debounce: \(try mouse.debounceMs()) ms.")

    case "backup":
        let path = try a.arg(2, "file path")
        try Data(cfg.bytes).write(to: URL(fileURLWithPath: path))
        print("Saved \(cfg.bytes.count) bytes to \(path).")

    case "restore":
        let path = try a.arg(2, "file path")
        let data = [UInt8](try Data(contentsOf: URL(fileURLWithPath: path)))
        guard data.count >= GloriousModelO.configUsed, data[0] == 0x04, data[1] == 0x11 else {
            throw HIDError.invalid("\(path) isn't a Model O config backup")
        }
        try mouse.writeConfig(MouseConfig(bytes: Array(data.prefix(GloriousModelO.configUsed))))
        print("Restored settings from \(path).")
        describe(try mouse.readConfig(), mouse: mouse)

    default:
        throw HIDError.invalid("Unknown mouse command '\(sub)'. Run `rigctl help`.")
    }
}

// MARK: - Keyboard

func runKeyboard(_ a: Args) throws {
    let sub = a.positional.count > 1 ? a.positional[1] : "info"
    let kb = try AlloyOriginsCore()
    let seconds = try a.double("for")

    if let b = try a.double("brightness") {
        guard (0...100).contains(b) else { throw HIDError.invalid("--brightness must be 0-100") }
        try kb.setBrightness(UInt8((b * 2.55).rounded()))
    }

    func hold() throws {
        print(seconds.map { "Holding for \($0)s..." } ?? "Lighting active. Press Ctrl-C to stop.")
        try kb.run(seconds: seconds)
    }

    switch sub {
    case "info":
        let i = try kb.info()
        let layout = i.variant == 0x09 ? "ANSI" : i.variant == 0x10 ? "ABNT2" : String(format: "unknown (0x%02x)", i.variant)
        print("HyperX Alloy Origins Core")
        print("  product: \(i.product)")
        print("  layout:  \(layout)")
        if a.options["raw"] != nil { print("  reply:   \(hex(i.raw))") }

    case "color":
        kb.fill(try RGB(parsing: try a.arg(2, "color")))
        try hold()

    case "brightness":
        guard let b = Double(try a.arg(2, "0-100")), (0...100).contains(b) else { throw HIDError.invalid("Brightness must be 0-100") }
        try kb.setBrightness(UInt8((b * 2.55).rounded()))
        print("Brightness command sent (\(Int(b))%).")

    case "keys":
        kb.fill(try a.options["base"].map { try RGB(parsing: $0) } ?? .black)
        let specs = Array(a.positional.dropFirst(2))
        guard !specs.isEmpty else { throw HIDError.invalid("Give key=color pairs, like w,a,s,d=red") }
        for spec in specs {
            let parts = spec.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw HIDError.invalid("'\(spec)' should look like w,a,s,d=red") }
            let color = try RGB(parsing: parts[1])
            for name in parts[0].split(separator: ",") {
                guard let idx = KeyMap.index(of: String(name)) else { throw HIDError.invalid("Unknown key '\(name)'") }
                kb.set(idx, color)
            }
        }
        try hold()

    case "index":
        guard let n = Int(try a.arg(2, "slot 0-93")), (0..<AlloyOriginsCore.ledSlots).contains(n) else {
            throw HIDError.invalid("Slot must be 0-93")
        }
        kb.fill(.black)
        kb.set(n, try RGB(parsing: a.positional.count > 3 ? a.positional[3] : "white"))
        try hold()

    case "wave":
        let speed = try a.double("speed") ?? 0.5
        print(seconds.map { "Wave for \($0)s..." } ?? "Wave running. Press Ctrl-C to stop.")
        try kb.run(seconds: seconds) { t in
            for e in KeyMap.entries { kb.set(e.index, RGB.hue(e.cx / KeyMap.width - t * speed)) }
            return true
        }

    case "sweep":
        let delay = try a.double("delay") ?? 1.0
        print("Lighting each slot for \(delay)s. Note any slot whose lit key doesn't match the name shown. Ctrl-C stops.")
        var current = -1
        try kb.run(seconds: nil) { t in
            let slot = Int(t / delay)
            if slot >= AlloyOriginsCore.ledSlots { return false }
            if slot != current {
                current = slot
                kb.fill(.black)
                kb.set(slot, RGB(r: 255, g: 255, b: 255))
                print(String(format: "  slot %2d  %@", slot, KeyMap.name(of: slot) ?? "(none in map)"))
                fflush(stdout)
            }
            return true
        }

    default:
        throw HIDError.invalid("Unknown kb command '\(sub)'. Run `rigctl help`.")
    }
}

// MARK: - Entry

/// Runs the command-line interface and returns the exit code.
func runCLI(_ raw: [String]) -> Int32 {
    Interrupt.install()
    let args = Args(raw)
    do {
        switch args.positional.first {
        case "mouse": try runMouse(args)
        case "kb", "keyboard": try runKeyboard(args)
        case nil, "help", "-h", "--help": print(usage)
        default: print(usage); return 64
        }
    } catch {
        FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
        return 1
    }
    return 0
}

let cliCommands: Set<String> = ["mouse", "kb", "keyboard", "help", "-h", "--help"]
