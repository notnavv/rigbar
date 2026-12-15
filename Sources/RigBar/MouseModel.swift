import Foundation
import SwiftUI

/// The mouse panel's state. Reads and writes go through a serial background
/// queue; edits only reach the mouse when the user presses Apply, because
/// each write goes to the mouse's own memory.
@MainActor
final class MouseModel: ObservableObject {
    @Published var effect: MouseEffect = .static
    @Published var color1 = RGB(r: 255, g: 255, b: 255)
    @Published var color2 = RGB(r: 0, g: 128, b: 255)
    @Published var brightness = 4
    @Published var speed = 2
    @Published var dpis: [Int] = [400, 800, 1600, 3200]
    @Published var activeStage = 0
    @Published var status = "Not read yet"
    @Published var connected = false
    @Published var busy = false
    @Published var dirty = false
    @Published var needsPermission = false
    @Published var firmware = ""

    @Published var finish: ShellFinish = .matteWhite
    let profiles = ProfileList<MouseProfileValue>(key: "mouseProfiles.v2", initial: MouseProfileValue())

    private let queue = DispatchQueue(label: "RigBar.mouse")

    init() {
        let v = profiles.selected.value
        finish = v.look.finish
    }

    var look: MouseLook {
        MouseLook(effect: effect, color1: color1, color2: color2, brightness: brightness, speed: speed, finish: finish)
    }

    var profileValue: MouseProfileValue { MouseProfileValue(look: look, dpis: dpis, active: activeStage) }

    /// Switch profile: puts its settings on the mouse.
    func selectProfile(_ id: UUID) {
        profiles.select(id)
        let v = profiles.selected.value
        effect = v.look.effect; color1 = v.look.color1; color2 = v.look.color2
        brightness = v.look.brightness; speed = v.look.speed; finish = v.look.finish
        dpis = v.dpis; activeStage = min(v.active, v.dpis.count - 1)
        changed()
    }

    func setFinish(_ f: ShellFinish) { finish = f; profiles.updateSelected(profileValue) }

    static let effects: [MouseEffect] = [.static, .breathing, .rainbow, .wave, .spectrumCycle, .spectrumBreathing, .tail, .rave, .off]

    var colorCount: Int {
        switch effect { case .static, .breathing: 1; case .rave: 2; default: 0 }
    }

    func load() {
        guard !busy else { return }
        busy = true
        queue.async {
            let result = Result { () -> (MouseConfig, String) in
                let m = try GloriousModelO()
                return (try m.readConfig(), (try? m.firmware()) ?? "?")
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                switch result {
                case .success(let (cfg, fw)):
                    let l = cfg.lightingState()
                    self.effect = l.effect
                    if l.colors.count > 0 { self.color1 = l.colors[0] }
                    if l.colors.count > 1 { self.color2 = l.colors[1] }
                    self.brightness = l.brightness
                    self.speed = l.speed
                    self.dpis = cfg.dpiStages
                    self.activeStage = min(cfg.activeStage, max(0, cfg.dpiCount - 1))
                    self.connected = true
                    self.dirty = false
                    self.firmware = fw
                    self.needsPermission = false
                    self.status = "Connected"
                    self.profiles.updateSelected(self.profileValue)
                case .failure(let e):
                    self.connected = false
                    if case HIDError.notFound = e {
                        self.status = "Not connected"
                    } else if !Permissions.inputMonitoringGranted {
                        self.needsPermission = true
                        self.status = "Needs Input Monitoring"
                    } else {
                        self.status = "\(e)"
                    }
                }
            }
        }
    }

    private var pendingSave: DispatchWorkItem?
    private var editGeneration = 0
    @Published var saveState: SaveState = .saved

    enum SaveState: Equatable { case saved, pending, saving, failed(String) }

    /// Call after any edit: saves to the mouse 0.6 s after the last change,
    /// so dragging a control produces one write instead of dozens.
    func changed() {
        profiles.updateSelected(profileValue)
        dirty = true
        editGeneration += 1
        saveState = .pending
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.apply() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func apply() {
        guard connected else { return }
        if busy {  // a write is in flight; try again right after it
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.apply() }
            return
        }
        guard dirty else { return }
        busy = true
        saveState = .saving
        let generation = editGeneration
        let effect = effect, colors = [color1, color2], brightness = brightness, speed = speed
        let dpis = dpis, active = activeStage
        queue.async {
            let result = Result { () -> Void in
                let m = try GloriousModelO()
                var cfg = try m.readConfig()
                try cfg.setLighting(effect, colors: colors, brightness: brightness, speed: speed, direction: 1)
                try cfg.setDPIs(dpis, colors: nil)
                cfg.activeStage = min(active, dpis.count - 1)
                try m.writeConfig(cfg)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                switch result {
                case .success:
                    // Edits made while writing get their own save.
                    if self.editGeneration == generation {
                        self.dirty = false
                        self.saveState = .saved
                    } else {
                        self.apply()
                    }
                case .failure(let e):
                    self.saveState = .failed("\(e)")
                }
            }
        }
    }

    /// Turns the mouse's lights off (or back to the saved look) without changing
    /// the saved settings. Used when the Mac sleeps or locks. With `wait` the
    /// write finishes before this returns, which matters right before sleep.
    func setLightsSuspended(_ off: Bool, wait: Bool = false) {
        guard connected, effect != .off else { return }
        let effect = off ? MouseEffect.off : effect, colors = [color1, color2], brightness = brightness, speed = speed
        let work = {
            _ = try? { () throws -> Void in
                let m = try GloriousModelO()
                var cfg = try m.readConfig()
                try cfg.setLighting(effect, colors: colors, brightness: brightness, speed: speed, direction: 1)
                try m.writeConfig(cfg)
            }()
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    func switchStage(_ i: Int) {
        guard dpis.indices.contains(i), i != activeStage else { return }
        activeStage = i
        changed()
    }

    func addStage() {
        guard dpis.count < 6 else { return }
        dpis.append(min(12000, (dpis.last ?? 800) * 2))
        changed()
    }

    func removeStage(_ i: Int) {
        guard dpis.count > 1, dpis.indices.contains(i) else { return }
        dpis.remove(at: i)
        if activeStage >= dpis.count { activeStage = dpis.count - 1 }
        changed()
    }

    /// Binding that saves automatically when the user edits it.
    func autosaving<T>(_ keyPath: ReferenceWritableKeyPath<MouseModel, T>) -> Binding<T> {
        Binding(get: { self[keyPath: keyPath] }, set: { self[keyPath: keyPath] = $0; self.changed() })
    }
}

struct MouseProfileValue: Codable, Equatable {
    var look = MouseLook()
    var dpis: [Int] = [400, 800, 1600, 3200]
    var active = 3
}
