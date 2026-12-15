import AppKit
import CoreImage
import SwiftUI

/// Pre-decoded pictures and light masks for the device views.
///
/// Drawing cost is the whole point of this file. Everything that doesn't change
/// from frame to frame (the photos, the blurred glow shapes) is decoded and
/// blurred once, here. Each frame then only paints a small color map, one pixel
/// per few photo pixels, which the GPU stretches and clips with these masks.
enum DeviceArt {
    /// Loads a bundled PNG fully decoded, so drawing it never re-inflates the file.
    static func decoded(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        guard let ctx = rgbaContext(img.width, img.height) else { return img }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.makeImage() ?? img
    }

    static func rgbaContext(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// A white image whose alpha is the given shape, blurred once.
    static func mask(_ w: Int, _ h: Int, blur: Double, draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = rgbaContext(w, h) else { return nil }
        // Draw in top-left coordinates, like the photo's pixel grid.
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
        draw(ctx)
        guard let sharp = ctx.makeImage() else { return nil }
        guard blur > 0 else { return sharp }
        let ci = CIImage(cgImage: sharp).clampedToExtent().applyingGaussianBlur(sigma: blur)
            .cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(ci, from: CGRect(x: 0, y: 0, width: w, height: h))
    }

    /// Wraps raw RGBA bytes (premultiplied) as an image without copying twice.
    static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

// MARK: - Keyboard

/// Everything static about the keyboard picture, built on first use.
final class KeyboardArt {
    static let shared = KeyboardArt()

    let base: CGImage?
    /// Skirts (the translucent ring under each white top) plus the faint spill
    /// on the plate, in one mask: they never overlap and take the same color.
    let lightMask: CGImage?
    /// The legends printed on the key tops.
    let legendMask: CGImage?

    /// The color map's size, and which key each of its pixels belongs to
    /// (the nearest key, so a key's color reaches into the gaps around it).
    let mapW: Int, mapH: Int
    let owner: [Int32]

    static let size = CGSize(width: 1710, height: 646)
    static let mapScale = 4

    private init() {
        base = DeviceArt.decoded("keyboard-photo")
        let W = Int(Self.size.width), H = Int(Self.size.height)
        let keys = KeyMap.entries

        func rounded(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

        // Plate spill: soft halos around each key, minus the keys, inside the board.
        let spill = DeviceArt.mask(W, H, blur: 9) { ctx in
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            for k in keys { ctx.addPath(rounded(KeyboardRender.rect(k).insetBy(dx: -10, dy: -8).offsetBy(dx: 0, dy: 4), 12)) }
            ctx.fillPath()
        }
        let skirts = DeviceArt.mask(W, H, blur: 1.2) { ctx in
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            for k in keys {
                ctx.addPath(rounded(KeyboardRender.rect(k), 7))
                ctx.addPath(rounded(KeyboardRender.top(k), 6))
            }
            ctx.fillPath(using: .evenOdd)
        }
        lightMask = Self.combine(W, H, spill: spill, skirts: skirts, base: base, keys: keys)

        // Legends, limited to the key tops.
        legendMask = DeviceArt.decoded("keyboard-glow").flatMap { legends in
            DeviceArt.mask(W, H, blur: 0) { ctx in
                for k in keys { ctx.addRect(KeyboardRender.top(k)) }
                ctx.clip()
                // The context is flipped to top-left; draw the image upright.
                ctx.saveGState(); ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
                ctx.draw(legends, in: CGRect(x: 0, y: 0, width: W, height: H))
                ctx.restoreGState()
            }
        }

        // Owner map.
        mapW = W / Self.mapScale; mapH = H / Self.mapScale
        var own = [Int32](repeating: -1, count: mapW * mapH)
        let rects = keys.map { (KeyboardRender.rect($0), Int32($0.index)) }
        for y in 0..<mapH {
            for x in 0..<mapW {
                let p = CGPoint(x: (Double(x) + 0.5) * Double(Self.mapScale), y: (Double(y) + 0.5) * Double(Self.mapScale))
                var best = Double.infinity, who: Int32 = -1
                for (r, i) in rects {
                    let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
                    let d = dx * dx + dy * dy
                    if d < best { best = d; who = i }
                }
                own[y * mapW + x] = best < 40 * 40 ? who : -1
            }
        }
        owner = own
    }

    /// skirts * 0.88 + spill * 0.38 (off the keys, inside the board), as one alpha mask.
    private static func combine(_ W: Int, _ H: Int, spill: CGImage?, skirts: CGImage?, base: CGImage?, keys: [KeyCap]) -> CGImage? {
        func alpha(_ img: CGImage?) -> [UInt8]? {
            guard let img, let ctx = DeviceArt.rgbaContext(W, H) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            guard let data = ctx.data else { return nil }
            let p = data.bindMemory(to: UInt8.self, capacity: W * H * 4)
            return (0..<(W * H)).map { p[$0 * 4 + 3] }
        }
        let keyArea = alpha(DeviceArt.mask(W, H, blur: 0) { ctx in
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            for k in keys { ctx.addPath(CGPath(roundedRect: KeyboardRender.rect(k), cornerWidth: 7, cornerHeight: 7, transform: nil)) }
            ctx.fillPath()
        })
        guard let sp = alpha(spill), let sk = alpha(skirts), let ka = keyArea else { return nil }
        let board = alpha(base)
        var out = [UInt8](repeating: 0, count: W * H * 4)
        for i in 0..<(W * H) {
            let onBoard = Double(board?[i] ?? 255) / 255
            let a = Double(sk[i]) * 0.88 + Double(sp[i]) * 0.38 * (1 - Double(ka[i]) / 255) * onBoard
            let v = UInt8(min(255, a))
            out[i * 4] = v; out[i * 4 + 1] = v; out[i * 4 + 2] = v; out[i * 4 + 3] = v
        }
        return DeviceArt.image(out, W, H)
    }

    /// Paints the two color maps for one frame: key light, and legend color.
    func maps(_ frame: [RGB]) -> (light: CGImage?, legend: CGImage?) {
        // Per-key colors first (94 slots), then a cheap lookup per map pixel.
        var light = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 0), count: AlloyOriginsCore.ledSlots)
        var legend = light
        for (i, c) in frame.enumerated() where i < light.count {
            let m = Double(max(c.r, c.g, c.b)) / 255
            guard m > 0.01 else { continue }
            var r = Double(c.r) / 255 / m, g = Double(c.g) / 255 / m, b = Double(c.b) / 255 / m
            light[i] = Self.premul(r, g, b, m)
            let f = min(1, 0.6 / max(0.001, 0.3 * r + 0.59 * g + 0.11 * b))
            r *= f; g *= f; b *= f
            legend[i] = Self.premul(r, g, b, min(1, m * 1.5))
        }
        let n = mapW * mapH
        var a = [UInt8](repeating: 0, count: n * 4), l = a
        owner.withUnsafeBufferPointer { own in
            for p in 0..<n {
                let k = Int(own[p])
                guard k >= 0 else { continue }
                let c = light[k], d = legend[k], o = p * 4
                a[o] = c.0; a[o + 1] = c.1; a[o + 2] = c.2; a[o + 3] = c.3
                l[o] = d.0; l[o + 1] = d.1; l[o + 2] = d.2; l[o + 3] = d.3
            }
        }
        return (DeviceArt.image(a, mapW, mapH), DeviceArt.image(l, mapW, mapH))
    }

    private static func premul(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> (UInt8, UInt8, UInt8, UInt8) {
        func q(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        return (q(r * a), q(g * a), q(b * a), q(a))
    }
}

// MARK: - Mouse

final class MouseArt {
    static let shared = MouseArt()
    let base: CGImage?
    let glow: CGImage?
    /// The glow mask blurred once, for the bloom around the lights.
    let bloom: CGImage?

    private init() {
        base = DeviceArt.decoded("mouse-base")
        glow = DeviceArt.decoded("mouse-glow")
        bloom = glow.flatMap { g in
            DeviceArt.mask(g.width, g.height, blur: 14) { ctx in
                ctx.saveGState(); ctx.translateBy(x: 0, y: CGFloat(g.height)); ctx.scaleBy(x: 1, y: -1)
                ctx.draw(g, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
                ctx.restoreGState()
            }
        }
    }
}

// MARK: - Live keyboard preview

/// The window's animated keyboard, drawn with Core Animation layers rather
/// than SwiftUI: each frame only swaps two small color-map images, so SwiftUI
/// doesn't re-diff or re-upload anything. Selection outlines and clicks are
/// handled by a SwiftUI overlay that only changes when the selection does.
struct KeyboardLiveView: NSViewRepresentable {
    let keyboard: KeyboardModel
    var paused: Bool
    var interval: Double

    func makeNSView(context: Context) -> KeyboardLayerView {
        let v = KeyboardLayerView()
        v.source = { [weak keyboard] in
            guard let keyboard else { return [] }
            return EffectRenderer.frame(keyboard.settings, t: EffectRenderer.now(), presses: KeyPressMonitor.shared.recent())
        }
        return v
    }

    func updateNSView(_ v: KeyboardLayerView, context: Context) {
        let s = keyboard.settings
        v.configure(onboard: s.effect == .hardware, paused: paused,
                    interval: s.effect.isStatic ? 0.25 : interval)
    }
}

final class KeyboardLayerView: NSView {
    var source: () -> [RGB] = { [] }
    private let baseLayer = CALayer(), lightLayer = CALayer(), legendLayer = CALayer()
    private let lightMask = CALayer(), legendMask = CALayer()
    /// One layer per key for each kind of light. Only their colors change per
    /// frame, so a frame never creates, converts or uploads an image.
    /// `spill` reaches into open plate areas; `tight` covers the key and half
    /// the gap to its neighbors and sits on top, so each gap takes the nearer key.
    private var spill: [Int: CALayer] = [:], tight: [Int: CALayer] = [:], legend: [Int: CALayer] = [:]
    private var timer: Timer?
    private var interval = 0.0, paused = true, onboard = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let art = KeyboardArt.shared
        baseLayer.contents = art.base
        lightMask.contents = art.lightMask
        legendMask.contents = art.legendMask
        lightLayer.mask = lightMask
        legendLayer.mask = legendMask
        let still: [String: CAAction] = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(),
                                         "backgroundColor": NSNull(), "hidden": NSNull()]
        for l in [baseLayer, lightLayer, legendLayer, lightMask, legendMask] {
            l.contentsGravity = .resize
            l.actions = still
        }
        func make() -> CALayer { let l = CALayer(); l.actions = still; return l }
        for k in KeyMap.entries { spill[k.index] = make(); tight[k.index] = make(); legend[k.index] = make() }
        // Spill layers first, so the tight ones cover them.
        for k in KeyMap.entries { lightLayer.addSublayer(spill[k.index]!) }
        for k in KeyMap.entries { lightLayer.addSublayer(tight[k.index]!) }
        for k in KeyMap.entries { legendLayer.addSublayer(legend[k.index]!) }
        layer?.addSublayer(baseLayer)
        layer?.addSublayer(lightLayer)
        layer?.addSublayer(legendLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [baseLayer, lightLayer, legendLayer] { l.frame = bounds }
        lightMask.frame = lightLayer.bounds
        legendMask.frame = legendLayer.bounds
        let scale = window?.backingScaleFactor ?? 2
        for l in [baseLayer, lightLayer, legendLayer, lightMask, legendMask] { l.contentsScale = scale }
        // Photo pixels (top-left origin) to layer points (bottom-left origin).
        let s = bounds.width / KeyboardArt.size.width, H = bounds.height
        func place(_ r: CGRect) -> CGRect { CGRect(x: r.minX * s, y: H - r.maxY * s, width: r.width * s, height: r.height * s) }
        for k in KeyMap.entries {
            let r = KeyboardRender.rect(k)
            spill[k.index]?.frame = place(r.insetBy(dx: -30, dy: -30))
            tight[k.index]?.frame = place(r.insetBy(dx: -4, dy: -4))
            legend[k.index]?.frame = place(KeyboardRender.top(k))
        }
        CATransaction.commit()
    }

    func configure(onboard: Bool, paused: Bool, interval: Double) {
        let changed = onboard != self.onboard || paused != self.paused || interval != self.interval
        self.onboard = onboard; self.paused = paused; self.interval = interval
        lightLayer.isHidden = onboard
        legendLayer.isHidden = onboard
        guard changed || timer == nil else { return }
        restartTimer()
    }

    /// Whether any of the window is on screen. Checked here rather than through
    /// SwiftUI, which stops updating views in a window you can't see.
    private var onScreen: Bool {
        guard let w = window else { return false }
        return w.isVisible && !w.isMiniaturized && w.occlusionState.contains(.visible)
    }

    private var occlusionObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let o = occlusionObserver { NotificationCenter.default.removeObserver(o); occlusionObserver = nil }
        guard let w = window else { timer?.invalidate(); timer = nil; return }
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                                   object: w, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartTimer() }
        }
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate(); timer = nil
        draw()
        guard !onboard, !paused, onScreen else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    private func draw() {
        guard !onboard else { return }
        let frame = source()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for k in KeyMap.entries {
            let c = frame.indices.contains(k.index) ? frame[k.index] : .black
            let m = Double(max(c.r, c.g, c.b)) / 255
            guard m > 0.01 else {
                spill[k.index]?.backgroundColor = nil; tight[k.index]?.backgroundColor = nil; legend[k.index]?.backgroundColor = nil
                continue
            }
            var r = Double(c.r) / 255 / m, g = Double(c.g) / 255 / m, b = Double(c.b) / 255 / m
            let light = CGColor(colorSpace: Self.srgb, components: [r, g, b, m])
            spill[k.index]?.backgroundColor = light
            tight[k.index]?.backgroundColor = light
            let f = min(1, 0.6 / max(0.001, 0.3 * r + 0.59 * g + 0.11 * b))
            r *= f; g *= f; b *= f
            legend[k.index]?.backgroundColor = CGColor(colorSpace: Self.srgb, components: [r, g, b, min(1, m * 1.5)])
        }
        CATransaction.commit()
    }

}

/// Selection outlines over the keyboard picture, plus clicking a key.
struct KeyboardSelectionOverlay: View {
    var selected: Set<String>
    var onTapKey: (KeyCap) -> Void

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / KeyboardArt.size.width
            Canvas { ctx, _ in
                for k in KeyMap.entries where selected.contains(k.name) {
                    let r = KeyboardRender.rect(k)
                    let q = CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s)
                    ctx.stroke(Path(roundedRect: q.insetBy(dx: 1, dy: 1), cornerRadius: 7 * s), with: .color(Theme.accent), lineWidth: 2.5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                let q = CGPoint(x: p.x / s, y: p.y / s)
                if let k = KeyMap.entries.first(where: { KeyboardRender.rect($0).insetBy(dx: -3, dy: -3).contains(q) }) { onTapKey(k) }
            }
        }
    }
}
