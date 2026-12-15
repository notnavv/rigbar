import SwiftUI
import AppKit

// MARK: - Theme

/// Flat, dark, tight-cornered styling. Glass is reserved for the native toolbar
/// and controls that float over the 3D view.
enum Theme {
    // Charcoal control area with a warm stage, peach accent.
    static let bg = Color(red: 0.165, green: 0.161, blue: 0.161)        // window / controls
    static let rail = Color(red: 0.137, green: 0.133, blue: 0.133)
    static let panel = Color(red: 0.176, green: 0.172, blue: 0.172)     // columns, panels
    static let raised = Color(red: 0.247, green: 0.243, blue: 0.243)    // chips, wells
    static let line = Color.white.opacity(0.09)
    static let text = Color.white.opacity(0.92)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.32)
    static let accent = Color(red: 0.95, green: 0.83, blue: 0.75)      // peach
    static let onAccent = Color(red: 0.16, green: 0.13, blue: 0.12)
    static let radius: CGFloat = 5
    // The stage above the controls.
    static let stage = LinearGradient(colors: [Color(red: 0.56, green: 0.52, blue: 0.50),
                                               Color(red: 0.74, green: 0.66, blue: 0.62),
                                               Color(red: 0.88, green: 0.78, blue: 0.74)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let stageText = Color(red: 0.13, green: 0.11, blue: 0.11)
    static let stageDim = Color(red: 0.13, green: 0.11, blue: 0.11).opacity(0.6)
}

struct ColumnHeader: View {
    let title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.dim)
            Spacer()
            if let trailing { trailing }
        }
        .padding(.bottom, 2)
    }
}

/// A titled column inside the bottom panel, separated by hairlines.
struct PanelColumn<Content: View>: View {
    let title: String
    var width: CGFloat? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ColumnHeader(title: title)
            content
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(width: width, alignment: .topLeading)
        .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Row<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 78, alignment: .leading)
            control
        }
        .frame(minHeight: 22)
    }
}

/// Compact selectable list row with an icon, like the effect list.
struct ListChoice: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 16)
                    .foregroundStyle(selected ? Theme.accent : Theme.dim)
                Text(title).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.8))
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(selected ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Theme.accent).frame(width: 2).padding(.vertical, 4) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Small key-shaped toggle used in the key palette. Sizes itself to its label.
struct KeyChip: View {
    let label: String
    let on: Bool
    var tint: Color = Theme.accent
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.onAccent : Theme.text.opacity(0.85))
                .padding(.horizontal, 7)
                .frame(minWidth: 28, minHeight: 24)
                .background(on ? tint : Theme.raised, in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

/// Native color well with a few quick presets.
struct ColorWellRow: View {
    @Binding var color: RGB
    static let presets: [RGB] = ["ff1e1e", "ff6a00", "ffd400", "00ff5a", "00e5ff", "0050ff", "8a2be2", "ff2e88", "ffffff"]
        .map { try! RGB(parsing: $0) }
    var body: some View {
        HStack(spacing: 5) {
            ColorPicker("", selection: rgbBinding($color), supportsOpacity: false).labelsHidden().frame(width: 38)
            ForEach(Self.presets, id: \.self) { c in
                Rectangle()
                    .fill(Color(c))
                    .frame(width: 13, height: 13)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(c == color ? 0.95 : 0.1), lineWidth: c == color ? 1.5 : 1))
                    .onTapGesture { color = c }
            }
        }
    }
}

struct ValueSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String
    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $value, in: range).controlSize(.small).tint(Theme.accent)
            Text(format(value)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.dim)
                .frame(width: 38, alignment: .trailing)
        }
    }
}

struct Notice: View {
    let text: String
    let button: String
    var restart = false
    let action: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button(button, action: action).controlSize(.small)
            if restart { Button("Restart RigBar") { relaunchApp() }.controlSize(.small) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.yellow.opacity(0.08))
        .overlay(Rectangle().fill(Color.yellow.opacity(0.5)).frame(width: 2), alignment: .leading)
    }
}

struct StatusDot: View {
    let text: String
    let ok: Bool
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Colors

extension Color {
    init(_ c: RGB) { self.init(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255) }
}

func rgbBinding(_ b: Binding<RGB>) -> Binding<Color> {
    Binding(
        get: { Color(b.wrappedValue) },
        set: { new in
            guard let ns = NSColor(new).usingColorSpace(.sRGB) else { return }
            b.wrappedValue = RGB(r: UInt8((ns.redComponent * 255).rounded()),
                                 g: UInt8((ns.greenComponent * 255).rounded()),
                                 b: UInt8((ns.blueComponent * 255).rounded()))
        }
    )
}

/// Quits and reopens RigBar. macOS only applies Input Monitoring after a restart.
func relaunchApp() {
    let path = Bundle.main.bundleURL.path
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
    try? p.run()
    NSApp.terminate(nil)
}

// MARK: - Keyboard render

enum KeyLabels {
    static let map: [String: String] = [
        "esc": "ESC", "prtsc": "PRTSC", "scrlk": "SCRLK", "pause": "PAUSE", "backspace": "←",
        "insert": "INS", "home": "HOME", "pgup": "PGUP", "tab": "TAB", "delete": "DEL", "end": "END",
        "pgdn": "PGDN", "caps": "CAPS", "enter": "ENTER", "lshift": "SHIFT", "rshift": "SHIFT",
        "lctrl": "CTRL", "lwin": "⊞", "lalt": "ALT", "space": "", "ralt": "ALT", "fn": "FN", "menu": "≣",
        "rctrl": "CTRL", "up": "▲", "down": "▼", "left": "◀", "right": "▶",
        "`": "~ `", "1": "1!", "2": "2@", "3": "3#", "4": "4$", "5": "5%", "6": "6^", "7": "7&", "8": "8*",
        "9": "9(", "0": "0)", "-": "_ -", "=": "=+", "[": "{[", "]": "}]", "\\": "|\\", ";": ":;", "'": "\" '",
        ",": ",<", ".": ".>", "/": "/?",
    ]
    static func label(_ name: String) -> String { map[name] ?? name.uppercased() }
    /// Labels for the key palette, where left and right modifiers need telling apart.
    static func short(_ name: String) -> String {
        switch name {
        case "lshift": "L Shift"; case "rshift": "R Shift"; case "lctrl": "L Ctrl"; case "rctrl": "R Ctrl"
        case "lalt": "L Alt"; case "ralt": "R Alt"; case "lwin": "Win"; case "menu": "Menu"; case "space": "Space"
        case "backspace": "Backspace"; case "enter": "Enter"; case "caps": "Caps"; case "tab": "Tab"; case "fn": "Fn"
        default: label(name)
        }
    }
}

/// Loads a picture bundled in the app's Resources.
enum Art {
    static func image(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    }
}

/// The Alloy Origins Core product photo (unlit), lit the way the real board is:
/// each key's LED shines through the translucent skirt under the white top and
/// through the legend. The plate stays black, so the gaps between keys always show.
struct KeyboardRender: View {
    let frame: [RGB]
    var onboard = false
    var selected: Set<String> = []
    var onTapKey: ((KeyCap) -> Void)? = nil

    private static let base = Art.image("keyboard-photo")
    private static let legends = Art.image("keyboard-glow")   // dark print on the caps

    // Where KeyMap units land in the photo (pixels, after cropping).
    static let size = CGSize(width: 1710, height: 646)
    private static let unit = 90.4, originX = 31.0, keyHeight = 85.0
    private static let rowTop: [Double: Double] = [0: 39, 1.5: 159, 2.5: 251, 3.5: 344, 4.5: 434, 5.5: 526]

    /// The whole cap, skirt included.
    static func rect(_ k: KeyCap) -> CGRect {
        CGRect(x: originX + k.x * unit + 2, y: rowTop[k.y] ?? 0, width: k.w * unit - 6, height: keyHeight)
    }
    /// The flat white top, where the legend is.
    static func top(_ k: KeyCap) -> CGRect {
        let r = rect(k)
        return CGRect(x: r.minX + 8, y: r.minY + 3, width: r.width - 16, height: r.height - 18)
    }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / Self.size.width
            ZStack(alignment: .topLeading) {
                if let base = Self.base {
                    Image(nsImage: base).resizable()
                    if !onboard, let legends = Self.legends {
                        // A faint spill on the plate around each key, kept off the caps
                        // and inside the keyboard's edge.
                        Canvas { ctx, _ in
                            for k in KeyMap.entries {
                                guard let (c, m) = light(k) else { continue }
                                let r = scaled(Self.rect(k).insetBy(dx: -10, dy: -8).offsetBy(dx: 0, dy: 4), s)
                                ctx.fill(Path(roundedRect: r, cornerRadius: 12 * s), with: .color(c.opacity(m)))
                            }
                        }
                        .blur(radius: 9 * s)
                        .mask(Canvas { ctx, size in
                            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                            ctx.blendMode = .clear
                            for k in KeyMap.entries {
                                ctx.fill(Path(roundedRect: scaled(Self.rect(k), s), cornerRadius: 7 * s), with: .color(.white))
                            }
                        })
                        .mask(Image(nsImage: base).resizable())
                        .opacity(0.38)
                        // Skirts: the ring between each cap's outline and its top.
                        Canvas { ctx, _ in
                            for k in KeyMap.entries {
                                guard let (c, m) = light(k) else { continue }
                                var ring = Path(roundedRect: scaled(Self.rect(k), s), cornerRadius: 7 * s)
                                ring.addPath(Path(roundedRect: scaled(Self.top(k), s), cornerRadius: 6 * s))
                                ctx.fill(ring, with: .color(c.opacity(0.88 * m)), style: FillStyle(eoFill: true))
                            }
                        }
                        .blur(radius: 1.2 * s)
                        // Legends: the key's color, kept dark enough to read on the white top.
                        Canvas { ctx, _ in
                            for k in KeyMap.entries {
                                guard let (c, m) = light(k, legend: true) else { continue }
                                ctx.fill(Path(scaled(Self.top(k), s)), with: .color(c.opacity(min(1, m * 1.5))))
                            }
                        }
                        .mask(Image(nsImage: legends).resizable())
                    }
                }
                Canvas { ctx, _ in
                    for k in KeyMap.entries where selected.contains(k.name) {
                        ctx.stroke(Path(roundedRect: scaled(Self.rect(k), s).insetBy(dx: 1, dy: 1), cornerRadius: 7 * s),
                                   with: .color(Theme.accent), lineWidth: 2.5)
                    }
                }
            }
            .drawingGroup()
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                let q = CGPoint(x: p.x / s, y: p.y / s)
                if let k = KeyMap.entries.first(where: { Self.rect($0).insetBy(dx: -3, dy: -3).contains(q) }) { onTapKey?(k) }
            }
        }
        .aspectRatio(Self.size, contentMode: .fit)
    }

    private func scaled(_ r: CGRect, _ s: Double) -> CGRect {
        CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s)
    }

    /// The key's hue at full strength, and how bright it is (0...1). Legends cap
    /// their lightness so white or yellow light still reads on a white cap.
    private func light(_ k: KeyCap, legend: Bool = false) -> (Color, Double)? {
        let c = frame.indices.contains(k.index) ? frame[k.index] : .black
        let m = Double(max(c.r, c.g, c.b)) / 255
        guard m > 0.01 else { return nil }
        var r = Double(c.r) / 255 / m, g = Double(c.g) / 255 / m, b = Double(c.b) / 255 / m
        if legend {
            let f = min(1, 0.6 / (0.3 * r + 0.59 * g + 0.11 * b))
            r *= f; g *= f; b *= f
        }
        return (Color(.sRGB, red: r, green: g, blue: b), m)
    }
}
