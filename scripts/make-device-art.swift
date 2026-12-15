// Builds device artwork from a product photo on a plain background:
//   <name>-photo.png  the device cut out of its background, lights as photographed
//   <name>-base.png   the same with the lights turned off
//   <name>-glow.png   white where light is, alpha = light intensity
// Prints the crop rectangle so code can map photo coordinates onto the art.
// Usage: swift scripts/make-device-art.swift <photo> <outdir> <name>
import AppKit
import Vision

let args = CommandLine.arguments
guard args.count >= 4 else { print("usage: make-device-art <photo> <outdir> <name>"); exit(2) }
let src = URL(fileURLWithPath: args[1]), out = URL(fileURLWithPath: args[2]), name = args[3]

guard let isrc = CGImageSourceCreateWithURL(src as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(isrc, 0, nil) else { print("can't read image"); exit(1) }
let W = cg.width, H = cg.height
// "--white-bg": take the background as the near-white area reachable from the border
// instead of asking Vision (Vision can miss parts of wide, flat devices).
let whiteBG = CommandLine.arguments.contains("--white-bg")
var hasAlpha = false
// "--keys": stronger neutralizing for white keycaps, with legends left mid-grey so they read.
let keysMode = CommandLine.arguments.contains("--keys")
// "--unlit": the photo has no lighting; <name>-glow.png becomes a mask of the dark
// print (legends, logos) instead, which the app colors as shine-through legends.
let unlit = CommandLine.arguments.contains("--unlit")

var px = [UInt8](repeating: 0, count: W * H * 4)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))

// Photos that already have a transparent background need no cutout.
hasAlpha = px[3] == 0 && px[(W * H - 1) * 4 + 3] < 3
// Foreground mask from Vision.
var maskBuf: CVPixelBuffer? = nil
if !hasAlpha {
    let req = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: cg)
    try handler.perform([req])
    guard let obs = req.results?.first else { print("no foreground found"); exit(1) }
    maskBuf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
}
if hasAlpha { print("using the photo's own transparency") }
if let mb = maskBuf { CVPixelBufferLockBaseAddress(mb, .readOnly) }
let mW = maskBuf.map(CVPixelBufferGetWidth) ?? 1, mH = maskBuf.map(CVPixelBufferGetHeight) ?? 1
let mRow = maskBuf.map(CVPixelBufferGetBytesPerRow) ?? 4
let mBase = maskBuf.flatMap(CVPixelBufferGetBaseAddress) ?? UnsafeMutableRawPointer.allocate(byteCount: 4, alignment: 4)
func fg(_ x: Int, _ y: Int) -> Float {
    if whiteBG {
        let i = (y * W + x) * 4
        let lo = min(px[i], px[i + 1], px[i + 2])
        return lo > 225 ? 0 : 1
    }
    let mx = min(mW - 1, x * mW / W), my = min(mH - 1, y * mH / H)
    return mBase.advanced(by: my * mRow).assumingMemoryBound(to: Float32.self)[mx]
}

// Fill holes in the mask: only what the border can reach through background is background.
var outside = [Bool](repeating: false, count: W * H)
var stack: [Int] = []
for x in 0..<W { stack.append(x); stack.append((H - 1) * W + x) }
for y in 0..<H { stack.append(y * W); stack.append(y * W + W - 1) }
while let p = stack.popLast() {
    if outside[p] { continue }
    let x = p % W, y = p / W
    if fg(x, y) > 0.5 { continue }
    outside[p] = true
    if x > 0 { stack.append(p - 1) }; if x < W - 1 { stack.append(p + 1) }
    if y > 0 { stack.append(p - W) }; if y < H - 1 { stack.append(p + W) }
}
func alpha(_ x: Int, _ y: Int) -> Float { hasAlpha ? Float(px[(y * W + x) * 4 + 3]) / 255 : (outside[y * W + x] ? fg(x, y) : 1) }


var photo = [UInt8](repeating: 0, count: W * H * 4)
var base = [UInt8](repeating: 0, count: W * H * 4)
var glow = [UInt8](repeating: 0, count: W * H * 4)
func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float { let t = max(0, min(1, (x - e0) / (e1 - e0))); return t * t * (3 - 2 * t) }
func u8(_ v: Float) -> UInt8 { UInt8(max(0, min(255, v * 255))) }

for y in 0..<H {
    for x in 0..<W {
        let i = (y * W + x) * 4
        let pa = max(Float(px[i + 3]) / 255, 1e-4)
        let r = min(1, Float(px[i]) / 255 / pa), g = min(1, Float(px[i + 1]) / 255 / pa), b = min(1, Float(px[i + 2]) / 255 / pa)
        let mx = max(r, g, b), mn = min(r, g, b)
        let sat = mx > 0 ? (mx - mn) / mx : 0
        // Light = saturated color; the white plastic, black case and grey logo are near-neutral.
        let light = smooth(0.14, 0.42, sat) * smooth(0.1, 0.4, mx)
        let a = alpha(x, y)
        // Lights off: bright lit areas (legends, diffusers, key sides) become light grey
        // plastic; dim lit areas (spill on the case, glow inside the shell) become dark.
        let off = keysMode ? 0.08 + 0.5 * smooth(0.3, 0.85, mx) : 0.06 + 0.72 * smooth(0.3, 0.85, mx)
        let w = keysMode ? min(1, light * 2.2) : light
        let w2 = unlit ? 0 : w
        let nr = r + (off - r) * w2, ng = g + (off - g) * w2, nb = b + (off - b) * w2
        photo[i] = u8(r * a); photo[i + 1] = u8(g * a); photo[i + 2] = u8(b * a); photo[i + 3] = u8(a)
        base[i] = u8(nr * a); base[i + 1] = u8(ng * a); base[i + 2] = u8(nb * a); base[i + 3] = u8(a)
        let lumP = 0.3 * r + 0.59 * g + 0.11 * b
        let ga = unlit ? (1 - smooth(0.25, 0.6, lumP)) * a
                       : max(0, min(1, light * (0.35 + 0.65 * mx) * 1.2 * a))
        glow[i] = u8(ga); glow[i + 1] = u8(ga); glow[i + 2] = u8(ga); glow[i + 3] = u8(ga)
    }
}

var minX = W, minY = H, maxX = 0, maxY = 0
for y in 0..<H { for x in 0..<W where base[(y * W + x) * 4 + 3] > 20
                                     {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
} }
let m = 10
let crop = CGRect(x: max(0, minX - m), y: max(0, minY - m),
                  width: min(W, maxX + m) - max(0, minX - m), height: min(H, maxY + m) - max(0, minY - m))

func write(_ data: inout [UInt8], _ file: String) {
    let c = CGContext(data: &data, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!.cropping(to: crop)!)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(file))
}
write(&photo, "\(name)-photo.png")
write(&base, "\(name)-base.png")
write(&glow, "\(name)-glow.png")
print("\(name): crop x=\(Int(crop.minX)) y=\(Int(crop.minY)) w=\(Int(crop.width)) h=\(Int(crop.height))")
