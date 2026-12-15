// Draws the RigBar app icon: a white keycap whose translucent skirt glows in a
// spectrum, floating over a charcoal tile with a warm underglow.
// Usage: swift scripts/make-icon.swift <out.png> [size]
import AppKit

let out = CommandLine.arguments[1]
let S = CGFloat(Int(CommandLine.arguments.dropFirst(2).first ?? "1024") ?? 1024)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let k = S / 1024
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
func rr(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

// Tile (Apple's grid: 824pt body on a 1024 canvas).
let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
let tilePath = rr(tile, 185 * k)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: c(0, 0, 0, 0.45))
ctx.addPath(tilePath); ctx.setFillColor(c(0.15, 0.145, 0.145)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [c(0.22, 0.21, 0.21), c(0.1, 0.095, 0.095)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
// Warm underglow.
let warm = CGGradient(colorsSpace: cs, colors: [c(0.95, 0.72, 0.62, 0.55), c(0.95, 0.72, 0.62, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(warm, startCenter: CGPoint(x: 512 * k, y: 300 * k), startRadius: 0,
                       endCenter: CGPoint(x: 512 * k, y: 300 * k), endRadius: 420 * k, options: [])

// Keycap.
let cap = CGRect(x: 262 * k, y: 300 * k, width: 500 * k, height: 470 * k)
let capPath = rr(cap, 70 * k)
// Spectrum glow under the cap.
let spectrum: [CGColor] = [c(0.1, 0.85, 1), c(0.45, 0.35, 1), c(1, 0.25, 0.8), c(1, 0.45, 0.25), c(1, 0.85, 0.2)]
let spec = CGGradient(colorsSpace: cs, colors: spectrum as CFArray, locations: [0, 0.3, 0.55, 0.8, 1])!
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 90 * k, color: c(0.75, 0.4, 1, 0.9))
ctx.addPath(rr(cap.insetBy(dx: 10 * k, dy: 10 * k), 70 * k)); ctx.setFillColor(c(0.6, 0.4, 1, 1)); ctx.fillPath()
ctx.restoreGState()
// Skirt: the whole cap in the spectrum.
ctx.saveGState()
ctx.addPath(capPath); ctx.clip()
ctx.drawLinearGradient(spec, start: CGPoint(x: cap.minX, y: cap.minY), end: CGPoint(x: cap.maxX, y: cap.maxY), options: [])
// Light falling off toward the top of the skirt.
let fade = CGGradient(colorsSpace: cs, colors: [c(1, 1, 1, 0), c(1, 1, 1, 0.35)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: cap.minY), end: CGPoint(x: 0, y: cap.maxY), options: [])
ctx.restoreGState()
// White top, set back from the front edge so the skirt shows more at the bottom.
let top = CGRect(x: cap.minX + 44 * k, y: cap.minY + 92 * k, width: cap.width - 88 * k, height: cap.height - 120 * k)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 14 * k, color: c(0, 0, 0, 0.25))
ctx.addPath(rr(top, 52 * k))
let topGrad = CGGradient(colorsSpace: cs, colors: [c(1, 1, 1), c(0.9, 0.9, 0.92)] as CFArray, locations: [0, 1])!
ctx.clip()
ctx.drawLinearGradient(topGrad, start: CGPoint(x: 0, y: top.maxY), end: CGPoint(x: 0, y: top.minY), options: [])
ctx.restoreGState()
// Legend: a glowing "R" in the spectrum.
let font = NSFont.systemFont(ofSize: 230 * k, weight: .heavy)
let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
let attr = NSAttributedString(string: "R", attributes: [.font: italic, .foregroundColor: NSColor.white])
let line = CTLineCreateWithAttributedString(attr)
let bounds = CTLineGetImageBounds(line, ctx)
let origin = CGPoint(x: top.midX - bounds.width / 2 - bounds.minX, y: top.midY - bounds.height / 2 - bounds.minY + 6 * k)
ctx.saveGState()
ctx.textPosition = origin
// Draw the glyph as a clip, then fill it with the spectrum.
ctx.setTextDrawingMode(.clip)
CTLineDraw(line, ctx)
ctx.drawLinearGradient(spec, start: CGPoint(x: top.minX, y: top.minY), end: CGPoint(x: top.maxX, y: top.maxY), options: [])
ctx.restoreGState()
ctx.restoreGState()

// Hairline on the tile edge.
ctx.addPath(tilePath); ctx.setStrokeColor(c(1, 1, 1, 0.08)); ctx.setLineWidth(2 * k); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
