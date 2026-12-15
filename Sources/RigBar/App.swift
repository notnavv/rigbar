import SwiftUI
import AppKit
import ServiceManagement
import IOKit.hid

@main
enum Entry {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let first = args.first, cliCommands.contains(first) {
            exit(runCLI(args))
        }
        // `RigBar --snapshot <dir>`: renders the device pictures to PNGs, for checking the art.
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            MainActor.assumeIsolated { Snapshot.write(to: URL(fileURLWithPath: args[i + 1])) }
            exit(0)
        }
        // `open -n RigBar.app --args --diagnose`: records what macOS grants this app.
        if args.contains("--diagnose") {
            var lines = [
                "time: \(Date())",
                "bundle: \(Bundle.main.bundlePath)",
                "inputMonitoring: \(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue) (0 = granted, 1 = denied, 2 = unknown)",
                "accessibility: \(Permissions.accessibilityGranted)",
            ]
            do { let m = try GloriousModelO(); lines.append("mouse: opened, firmware \((try? m.firmware()) ?? "?")") }
            catch { lines.append("mouse: \(error)") }
            try? FileManager.default.createDirectory(at: Backups.folder, withIntermediateDirectories: true)
            try? lines.joined(separator: "\n").write(to: Backups.folder.appendingPathComponent("diagnose.txt"),
                                                     atomically: true, encoding: .utf8)
            exit(0)
        }
        RigBarApp.main()
    }
}

struct RigBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("RigBar", systemImage: "keyboard.badge.ellipsis") {
            PanelView(state: AppState.shared, keyboard: AppState.shared.keyboard, mouse: AppState.shared.mouse,
                      scroll: ScrollReverser.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

enum Device: String, CaseIterable, Identifiable {
    case keyboard, mouse
    var id: String { rawValue }
    var name: String { self == .keyboard ? "Alloy Origins Core" : "Model O" }
    var maker: String { self == .keyboard ? "HyperX" : "Glorious" }
    var symbol: String { self == .keyboard ? "keyboard" : "computermouse" }
}

/// One set of device models, shared by the menu-bar panel and the window.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    let keyboard = KeyboardModel()
    let mouse = MouseModel()
    @Published var device: Device = Device(rawValue: UserDefaults.standard.string(forKey: "selectedDevice") ?? "") ?? .keyboard {
        didSet { UserDefaults.standard.set(device.rawValue, forKey: "selectedDevice") }
    }
    private var timer: Timer?

    private init() {
        _ = DevicePresence.shared
        ScrollReverser.shared.update()
        LightsOffWatcher.shared.start(keyboard: keyboard, mouse: mouse)
        // Background housekeeping: pick up permission grants and replugged mice.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in AppState.shared.tick() }
        }
    }

    func tick() {
        if !mouse.connected, !mouse.busy, DevicePresence.shared.mouseConnected,
           Permissions.inputMonitoringGranted || !mouse.needsPermission {
            mouse.load()
        }
        if !DevicePresence.shared.mouseConnected, mouse.connected {
            mouse.connected = false
            mouse.status = "Not connected"
        }
        keyboard.updateTypingMonitor()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ask once for Input Monitoring: the Model O's settings channel needs it.
        if !Permissions.inputMonitoringGranted { Permissions.requestInputMonitoring() }
        Task { @MainActor in
            _ = AppState.shared
            AppState.shared.mouse.load()
            if UserDefaults.standard.object(forKey: MainWindow.openOnLaunchKey) as? Bool ?? true {
                MainWindow.shared.show()
            }
        }
    }

    /// Opening the app again (Finder, Spotlight, Dock) brings up the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in MainWindow.shared.show() }
        return true
    }
}

@MainActor
final class KeyboardModel: ObservableObject {
    @Published var settings: KBSettings {
        didSet { settings.save(); engine.settings = settings; profiles.updateSelected(settings); updateTypingMonitor() }
    }
    let profiles: ProfileList<KBSettings>
    @Published var status = "Starting…"
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
    @Published var typingPermissionMissing = false
    private let engine: KeyboardEngine

    init() {
        let p = ProfileList<KBSettings>(key: "keyboardProfiles", initial: KBSettings.load())
        profiles = p
        let s = p.selected.value
        settings = s
        engine = KeyboardEngine(settings: s)
        engine.onStatus = { [weak self] in self?.status = $0 }
        engine.start()
        updateTypingMonitor()
    }

    var connected: Bool { status == "Connected" || status == "Onboard lighting" || status.hasPrefix("Lights off") }

    func setAway(_ away: Bool, sleeping: Bool) {
        engine.away = away
        engine.sleeping = sleeping
    }

    func updateTypingMonitor() {
        if settings.needsTyping {
            typingPermissionMissing = !Permissions.inputMonitoringGranted
            if !typingPermissionMissing { KeyPressMonitor.shared.start() }
        } else {
            typingPermissionMissing = false
            KeyPressMonitor.shared.stop()
        }
    }

    func selectProfile(_ id: UUID) {
        profiles.select(id)
        settings = profiles.selected.value
    }

    func toggleHighlight(_ key: KeyCap) {
        var keys = settings.highlightKeys.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        if let i = keys.firstIndex(of: key.name) { keys.remove(at: i) } else { keys.append(key.name) }
        settings.highlightKeys = keys.joined(separator: ",")
    }

    var highlighted: Set<String> {
        Set(settings.highlightKeys.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init))
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Menu-bar panel

struct PanelView: View {
    @ObservedObject var state: AppState
    @ObservedObject var keyboard: KeyboardModel
    @ObservedObject var mouse: MouseModel
    @ObservedObject var scroll: ScrollReverser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $state.device) {
                    ForEach(Device.allCases) { d in Label(d.name, systemImage: d.symbol).tag(d) }
                }
                .labelsHidden().fixedSize()
                Spacer()
                if state.device == .keyboard {
                    StatusDot(text: keyboard.status, ok: keyboard.connected)
                } else {
                    StatusDot(text: mouse.status, ok: mouse.connected)
                }
            }

            if state.device == .keyboard { keyboardPanel } else { mousePanel }

            Divider()
            HStack {
                Button("Open RigBar…") { MainWindow.shared.show() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 330)
        .tint(Theme.accent)
    }

    private var keyboardPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Effect", selection: $keyboard.settings.effect) {
                ForEach(KBEffect.allCases) { Text($0.title).tag($0) }
            }
            Picker("Profile", selection: Binding(get: { keyboard.profiles.selectedID }, set: { keyboard.selectProfile($0) })) {
                ForEach(keyboard.profiles.profiles) { Text($0.name).tag($0.id) }
            }
            if keyboard.settings.effect.usesColors > 0 && !(keyboard.settings.effect.usesRainbow && keyboard.settings.rainbow) {
                ColorWellRow(color: $keyboard.settings.color)
            }
            if keyboard.settings.effect != .hardware {
                HStack {
                    Image(systemName: "sun.min").foregroundStyle(.secondary)
                    Slider(value: $keyboard.settings.brightness, in: 0.05...1).controlSize(.small)
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var mousePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if mouse.needsPermission {
                Notice(text: "Needs Input Monitoring.", button: "Allow", restart: true) {
                    Permissions.requestInputMonitoring(); Permissions.openInputMonitoringSettings()
                }
            } else if mouse.connected {
                Picker("Profile", selection: Binding(get: { mouse.profiles.selectedID }, set: { mouse.selectProfile($0) })) {
                    ForEach(mouse.profiles.profiles) { Text($0.name).tag($0.id) }
                }
                Picker("Lighting", selection: Binding(get: { mouse.effect }, set: { mouse.effect = $0; mouse.changed() })) {
                    ForEach(MouseModel.effects, id: \.self) { Text($0.title).tag($0) }
                }
                Text("DPI").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { mouse.activeStage }, set: { mouse.switchStage($0) })) {
                    ForEach(mouse.dpis.indices, id: \.self) { i in Text("\(mouse.dpis[i])").tag(i) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Toggle(isOn: $scroll.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reverse scroll wheel")
                    Text(scroll.statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            if scroll.needsPermission {
                Button("Grant Accessibility…") { scroll.requestPermission() }.controlSize(.small)
            }
        }
    }
}

extension ScrollReverser {
    var statusText: String {
        if !enabled { return "Off: the wheel follows macOS's setting" }
        if needsPermission { return "Needs Accessibility permission" }
        if active { return "On: flipped for the Model O only" }
        return "Waiting for the Model O to be plugged in"
    }
}

extension MouseEffect {
    var title: String {
        switch self {
        case .off: "Off"; case .static: "Static"; case .breathing: "Breathing"; case .rainbow: "Rainbow"
        case .wave: "Wave"; case .spectrumCycle: "Spectrum cycle"; case .spectrumBreathing: "Spectrum breathing"
        case .tail: "Tail"; case .rave: "Rave"; case .epilepsy: "Strobe"
        }
    }
}

@MainActor
enum Snapshot {
    static func write(to dir: URL) {
        func kb(_ name: String, _ edit: (inout KBSettings) -> Void) {
            var k = KBSettings(); k.brightness = 1; edit(&k)
            save(KeyboardRender(frame: EffectRenderer.frame(k, t: 3, presses: []), onboard: k.effect == .hardware,
                                selected: name == "wave" ? ["w", "a", "s", "d"] : [])
                    .frame(width: 1200).background(Theme.stage), dir.appendingPathComponent("snap-kb-\(name).png"))
        }
        kb("wave") { $0.effect = .wave }
        kb("white") { $0.effect = .solid; $0.color = RGB(r: 255, g: 255, b: 255) }
        kb("white-0") { $0.effect = .solid; $0.color = RGB(r: 255, g: 255, b: 255); $0.brightness = 0 }
        kb("red") { $0.effect = .solid; $0.color = RGB(r: 255, g: 30, b: 30) }
        kb("off") { $0.effect = .off }
        kb("fire") { $0.effect = .fire }
        kb("plasma") { $0.effect = .plasma }
        kb("rain") { $0.effect = .rain }
        for name in ["Synthwave", "Gamer Focus", "Northern Lights", "Matrix"] {
            kb("preset-" + name.replacingOccurrences(of: " ", with: "-")) {
                $0.effect = .custom; $0.layers = LayerPreset.all.first { $0.name == name }!.layers
            }
        }
    }
    private static func save<V: View>(_ v: V, _ url: URL) {
        let r = ImageRenderer(content: v)
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { print("render failed", url.lastPathComponent); return }
        try? png.write(to: url)
        print("wrote", url.path)
    }
}
