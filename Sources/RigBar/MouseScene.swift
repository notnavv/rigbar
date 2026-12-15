import SwiftUI
import AppKit

extension MouseEffect: Codable {}

// MARK: - Lighting simulation

/// What the 3D view needs to know to mirror the mouse's lighting.
struct MouseLook: Equatable, Codable {
    var effect: MouseEffect = .static
    var color1 = RGB(r: 255, g: 255, b: 255)
    var color2 = RGB(r: 0, g: 128, b: 255)
    var brightness = 4      // 1...4
    var speed = 2           // 1...3
    var finish: ShellFinish = .matteWhite
}

enum ShellFinish: String, CaseIterable, Identifiable, Codable {
    case matteWhite, matteBlack
    var id: String { rawValue }
    var title: String { self == .matteWhite ? "Matte White" : "Matte Black" }
    var imageName: String { self == .matteWhite ? "mouse-base-white" : "mouse-base-black" }
}

/// Approximates the Model O firmware effects. `p` runs once around the light
/// strips (0...0.5 left side front-to-back, 0.5...1 right side back-to-front);
/// `z` is the front-to-back position 0...1.
enum MouseLightSim {
    static func color(_ l: MouseLook, t: Double, p: Double, z: Double) -> RGB {
        let b = Double(l.brightness) / 4
        let rate = [0.18, 0.32, 0.55][max(0, min(2, l.speed - 1))]
        let period = [4.0, 3.0, 2.0][max(0, min(2, l.speed - 1))]
        let breath = 0.5 - 0.5 * cos(2 * .pi * t / period)
        let c: RGB
        switch l.effect {
        case .off: return .black
        case .static: c = l.color1
        case .breathing: c = l.color1.scaled(0.04 + 0.96 * breath)
        case .spectrumBreathing:
            let n = Int(floor(t / period))
            c = RGB.hue(Double(n % 7) / 7).scaled(0.04 + 0.96 * breath)
        case .rainbow: c = RGB.hue(p - t * rate)
        case .wave: c = RGB.hue(z * 0.8 - t * rate)
        case .spectrumCycle: c = RGB.hue(t * rate * 0.4)
        case .tail:
            let head = (t * rate * 1.4).truncatingRemainder(dividingBy: 1)
            var d = head - p
            if d < 0 { d += 1 }
            c = RGB.hue(t * 0.05).scaled(max(0, 1 - d * 5))
        case .rave:
            let k = Int(floor(t * Double(l.speed) * 2.5))
            c = k % 2 == 0 ? l.color1 : l.color2
        case .epilepsy:
            c = Int(floor(t * 12)) % 2 == 0 ? RGB(r: 255, g: 255, b: 255) : .black
        }
        return c.scaled(b)
    }
}


// MARK: - Picture

/// The Model O photo with its lighting redrawn live: the side strip, scroll
/// wheel and the glow through the honeycomb follow the selected effect.
struct MouseArtView: View {
    let look: MouseLook
    @ObservedObject private var pace = PreviewPace.shared


    private var animated: Bool { look.effect != .static && look.effect != .off }

    var body: some View {
        let art = MouseArt.shared
        if let base = art.base, let glow = art.glow, let bloom = art.bloom {
            TimelineView(.animation(minimumInterval: pace.interval, paused: !animated || pace.paused)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                let gradient = lights(t: t)
                ZStack {
                    Image(decorative: base, scale: 1).resizable()
                    if look.effect != .off {
                        // Bloom spilling onto the shell (pre-blurred once), then the lights.
                        gradient.mask(Image(decorative: bloom, scale: 1).resizable())
                            .opacity(0.8).blendMode(.screen)
                        gradient.mask(Image(decorative: glow, scale: 1).resizable())
                    }
                }
                .aspectRatio(CGSize(width: base.width, height: base.height), contentMode: .fit)
            }
        } else {
            Image(systemName: "computermouse").font(.system(size: 120)).foregroundStyle(Theme.stageDim)
        }
    }

    /// Light color across the picture, left (front of the mouse) to right (back).
    private func lights(t: Double) -> LinearGradient {
        let stops = (0...16).map { i -> Gradient.Stop in
            let x = Double(i) / 16
            let c = MouseLightSim.color(look, t: t, p: x, z: x)
            let m = Double(max(c.r, c.g, c.b)) / 255
            let k = m > 0 ? 1 / m : 0
            let col = Color(.sRGB, red: Double(c.r) / 255 * k, green: Double(c.g) / 255 * k, blue: Double(c.b) / 255 * k, opacity: m)
            return .init(color: col, location: x)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }
}
