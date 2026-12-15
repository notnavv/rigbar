import SwiftUI
import AppKit

/// The standalone RigBar window. While it's open RigBar acts like a normal app
/// (Dock icon, Cmd-Tab); when it closes RigBar goes back to living in the menu bar.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    static let shared = MainWindow()
    static let openOnLaunchKey = "openWindowOnLaunch"

    private var window: NSWindow?

    func show() {
        if window == nil {
            let s = AppState.shared
            let root = WindowContent(state: s, keyboard: s.keyboard, mouse: s.mouse, scroll: ScrollReverser.shared,
                                     kbProfiles: s.keyboard.profiles, mouseProfiles: s.mouse.profiles)
            let host = NSHostingController(rootView: root)
            host.sceneBridgingOptions = [.toolbars, .title]
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .unifiedTitleAndToolbar]
            w.toolbarStyle = .unified
            w.title = "RigBar"
            w.setContentSize(NSSize(width: 1180, height: 780))
            w.contentMinSize = NSSize(width: 1040, height: 680)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("RigBarMainWindow.v3")
            if !w.setFrameUsingName("RigBarMainWindow.v3") { w.center() }
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        PreviewPace.shared.windowVisible = true
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PreviewPace.shared.windowVisible = false
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let w = window else { return }
        PreviewPace.shared.windowVisible = w.occlusionState.contains(.visible) && !w.isMiniaturized
    }
}

/// How often the device previews redraw. They only animate while some of the
/// window is on screen, and slow down when RigBar isn't the frontmost app.
/// The real keyboard keeps its own pace either way.
@MainActor
final class PreviewPace: ObservableObject {
    static let shared = PreviewPace()
    @Published var windowVisible = true
    @Published private(set) var appActive = NSApp?.isActive ?? true

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PreviewPace.shared.appActive = true }
        }
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PreviewPace.shared.appActive = false }
        }
    }

    var paused: Bool { !windowVisible }
    /// Seconds between frames for a moving effect.
    var interval: Double { appActive ? 1 / 24 : 1 / 10 }
}

enum NavSection: String, CaseIterable, Identifiable {
    case lighting, keys, performance, settings
    var id: String { rawValue }
    var title: String {
        switch self { case .lighting: "Lighting"; case .keys: "Key Highlights"; case .performance: "Performance"; case .settings: "Settings" }
    }
    var symbol: String {
        switch self { case .lighting: "lightbulb.max"; case .keys: "keyboard"; case .performance: "gauge.with.dots.needle.67percent"; case .settings: "gearshape" }
    }
    static func items(for d: Device) -> [NavSection] { d == .keyboard ? [.lighting, .keys] : [.lighting, .performance] }
}

struct WindowContent: View {
    @ObservedObject var state: AppState
    @ObservedObject var keyboard: KeyboardModel
    @ObservedObject var mouse: MouseModel
    @ObservedObject var scroll: ScrollReverser
    @ObservedObject var kbProfiles: ProfileList<KBSettings>
    @ObservedObject var mouseProfiles: ProfileList<MouseProfileValue>
    @ObservedObject private var pace = PreviewPace.shared
    @State private var section: NavSection = .lighting

    var body: some View {
        HStack(spacing: 0) {
            rail
            Theme.line.frame(width: 1)
            if section != .settings {
                profiles.frame(width: 196)
                Theme.line.frame(width: 1)
            }
            VStack(spacing: 0) {
                notices
                if section == .settings {
                    SettingsPane(keyboard: keyboard, scroll: scroll)
                } else {
                    stage
                    Theme.line.frame(height: 1)
                    panel
                        .frame(height: 268)
                        .background(Theme.panel)
                }
            }
        }
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: state.device) { _, d in
            if section != .settings && !NavSection.items(for: d).contains(section) { section = .lighting }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    ForEach(Device.allCases) { d in
                        Button { state.device = d } label: { Label("\(d.maker) \(d.name)", systemImage: d.symbol) }
                    }
                } label: {
                    Label(state.device.name, systemImage: state.device.symbol).labelStyle(.titleAndIcon)
                }
                .fixedSize()
                .help("Choose a device")
            }
            ToolbarItem(placement: .primaryAction) {
                if state.device == .keyboard {
                    StatusDot(text: keyboard.status, ok: keyboard.connected).padding(.horizontal, 8)
                } else {
                    StatusDot(text: mouse.status, ok: mouse.connected).padding(.horizontal, 8)
                }
            }
        }
    }

    // MARK: Rail

    private var rail: some View {
        VStack(spacing: 4) {
            ForEach(NavSection.items(for: state.device)) { s in railButton(s) }
            Spacer()
            railButton(.settings)
        }
        .padding(.vertical, 12)
        .frame(width: 56)
        .background(Theme.rail)
    }

    private func railButton(_ s: NavSection) -> some View {
        Button { section = s } label: {
            Image(systemName: s.symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(section == s ? Theme.text : Theme.faint)
                .frame(width: 56, height: 42)
                .overlay(alignment: .leading) {
                    if section == s { Rectangle().fill(Theme.accent).frame(width: 2.5, height: 22) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.title)
    }

    // MARK: Profiles

    @State private var renaming: UUID?
    @State private var newName = ""

    private var profiles: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ColumnHeader(title: "Profiles")
                Button {
                    if state.device == .keyboard { kbProfiles.add(from: keyboard.settings) }
                    else { mouseProfiles.add(from: mouse.profileValue) }
                } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)) }
                .buttonStyle(.plain).foregroundStyle(Theme.dim).help("New profile from current settings")
            }
            .padding(.horizontal, 14).padding(.top, 14)

            ScrollView {
                VStack(spacing: 2) {
                    if state.device == .keyboard {
                        ForEach(kbProfiles.profiles) { p in
                            profileRow(p.id, p.name, selected: p.id == kbProfiles.selectedID,
                                       select: { keyboard.selectProfile(p.id) },
                                       duplicate: { kbProfiles.duplicate(p.id); keyboard.selectProfile(kbProfiles.selectedID) },
                                       delete: { kbProfiles.delete(p.id); keyboard.selectProfile(kbProfiles.selectedID) })
                        }
                    } else {
                        ForEach(mouseProfiles.profiles) { p in
                            profileRow(p.id, p.name, selected: p.id == mouseProfiles.selectedID,
                                       select: { mouse.selectProfile(p.id) },
                                       duplicate: { mouseProfiles.duplicate(p.id); mouse.selectProfile(mouseProfiles.selectedID) },
                                       delete: { mouseProfiles.delete(p.id); mouse.selectProfile(mouseProfiles.selectedID) })
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            Spacer(minLength: 0)
            Text(state.device == .keyboard ? "Changes save to the selected profile." : "Changes save to the mouse and the selected profile.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                .padding(14)
        }
        .background(Theme.panel)
        .alert("Rename Profile", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let id = renaming {
                    if state.device == .keyboard { kbProfiles.rename(id, to: newName) } else { mouseProfiles.rename(id, to: newName) }
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func profileRow(_ id: UUID, _ name: String, selected: Bool, select: @escaping () -> Void,
                            duplicate: @escaping () -> Void, delete: @escaping () -> Void) -> some View {
        Button(action: select) {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11)).foregroundStyle(selected ? Theme.accent : Theme.faint)
                Text(name).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.75))
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(selected ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rename…") { newName = name; renaming = id }
            Button("Duplicate", action: duplicate)
            Divider()
            Button("Delete", role: .destructive, action: delete)
        }
    }

    // MARK: Notices

    @ViewBuilder private var notices: some View {
        if state.device == .mouse && mouse.needsPermission {
            Notice(text: "RigBar needs Input Monitoring to reach the Model O's settings.", button: "Open Settings", restart: true) {
                Permissions.requestInputMonitoring(); Permissions.openInputMonitoringSettings()
            }
        }
        if state.device == .keyboard && keyboard.settings.needsTyping && keyboard.typingPermissionMissing {
            Notice(text: "\(keyboard.settings.effect.title) reacts to typing, which needs Input Monitoring.", button: "Open Settings", restart: true) {
                Permissions.requestInputMonitoring(); Permissions.openInputMonitoringSettings()
            }
        }
    }

    // MARK: Stage

    private var stageBackground: some View { Theme.stage }

    @ViewBuilder private var stage: some View {
        if state.device == .keyboard {
            ZStack(alignment: .bottomLeading) {
                stageBackground
                ZStack {
                    KeyboardLiveView(keyboard: keyboard, paused: pace.paused, interval: pace.interval)
                    KeyboardSelectionOverlay(selected: section == .keys ? keyboard.highlighted : [],
                                             onTapKey: { keyboard.toggleHighlight($0) })
                }
                .aspectRatio(KeyboardArt.size, contentMode: .fit)
                .padding(.horizontal, 44).padding(.vertical, 34)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text("HyperX Alloy Origins Core").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.stageText)
                    Text("\(keyboard.settings.effect.title) · \(keyboard.settings.effect.subtitle)")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.stageDim)
                }
                .padding(18)
            }
        } else {
            ZStack {
                stageBackground
                MouseArtView(look: mouse.look)
                    .padding(.horizontal, 70).padding(.top, 30).padding(.bottom, 70)
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(mouse.dpis[safe: mouse.activeStage] ?? 0)")
                                .font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(Theme.stageText)
                            Text("DPI · STAGE \(mouse.activeStage + 1) OF \(mouse.dpis.count)")
                                .font(.system(size: 10.5, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.stageDim)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("Glorious Model O").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.stageText)
                            Text(saveText).font(.system(size: 11.5)).foregroundStyle(Theme.stageDim)
                        }
                    }
                }
                .padding(18)
            }
        }
    }

    private var saveText: String {
        if !mouse.connected { return mouse.status }
        switch mouse.saveState {
        case .saved: return "\(mouse.effect.title) · saved on the mouse"
        case .pending: return "Saving…"
        case .saving: return "Writing to mouse…"
        case .failed(let e): return "Couldn't save: \(e)"
        }
    }

    // MARK: Bottom panel

    @ViewBuilder private var panel: some View {
        switch (state.device, section) {
        case (.keyboard, .keys): KeyPalette(model: keyboard)
        case (.keyboard, _): KeyboardLightingPanel(model: keyboard)
        case (.mouse, .performance): MousePerformancePanel(model: mouse, scroll: scroll)
        case (.mouse, _): MouseLightingPanel(model: mouse)
        }
    }
}

private struct VLine: View { var body: some View { Theme.line.frame(width: 1) } }

// MARK: - Keyboard panels

struct KeyboardLightingPanel: View {
    @ObservedObject var model: KeyboardModel
    private var s: KBSettings { model.settings }

    var body: some View {
        HStack(spacing: 0) {
            PanelColumn(title: "Effect", width: 210) {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(KBEffect.allCases) { e in
                            ListChoice(title: e.title, symbol: e.symbol, selected: s.effect == e) { model.settings.effect = e }
                        }
                    }
                }
            }
            VLine()
            if s.effect == .custom {
                LayerEditor(model: model)
            } else {
                simpleControls
            }
        }
    }

    @ViewBuilder private var simpleControls: some View {
            PanelColumn(title: "Color") {
                if s.effect == .hardware || s.effect == .off {
                    Text(s.effect == .off ? "All keys are dark." : "The keyboard is using its stored lighting.")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                } else {
                    if s.effect.usesRainbow {
                        Row(label: "Rainbow") { Toggle("", isOn: $model.settings.rainbow).toggleStyle(.switch).controlSize(.mini).labelsHidden() }
                    }
                    let rainbowOn = s.effect.usesRainbow && s.rainbow
                    if s.effect.usesColors >= 1 && !rainbowOn {
                        Row(label: s.effect.usesColors >= 2 ? "Primary" : "Color") { ColorWellRow(color: $model.settings.color) }
                    }
                    if s.effect.usesColors >= 2 && !rainbowOn {
                        Row(label: "Secondary") { ColorWellRow(color: $model.settings.color2) }
                    }
                    if s.effect.usesBackground {
                        Row(label: "Background") { ColorWellRow(color: $model.settings.background) }
                    }
                    if s.effect.usesColors == 0 && !s.effect.usesBackground {
                        Text("Uses the full spectrum.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                }
            }
            VLine()
            PanelColumn(title: "Motion", width: 300) {
                Row(label: "Brightness") {
                    ValueSlider(value: $model.settings.brightness, range: 0.05...1) { "\(Int($0 * 100))%" }
                }
                if s.effect.usesSpeed {
                    Row(label: "Speed") { ValueSlider(value: $model.settings.speed, range: 0.1...2) { String(format: "%.1f×", $0) } }
                }
                if s.effect.usesDirection {
                    Row(label: "Direction") {
                        Picker("", selection: $model.settings.direction) {
                            ForEach(WaveDirection.allCases) { Image(systemName: $0.symbol).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                    }
                }
                if s.effect.usesDensity {
                    Row(label: "Density") { ValueSlider(value: $model.settings.density, range: 0.05...0.8) { "\(Int($0 * 100))%" } }
                }
            }
    }
}

struct KeyPalette: View {
    @ObservedObject var model: KeyboardModel

    static let groups: [(String, [String], CGFloat)] = [
        ("Function", ["esc", "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12", "prtsc", "scrlk", "pause"], 196),
        ("Number", ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="], 166),
        ("Characters", Array("qwertyuiopasdfghjklzxcvbnm").map(String.init) + ["[", "]", "\\", ";", "'", ",", ".", "/"], 300),
        ("Modifiers", ["tab", "caps", "lshift", "rshift", "lctrl", "rctrl", "lwin", "lalt", "ralt", "fn", "menu", "space", "enter", "backspace"], 236),
        ("Navigation", ["insert", "home", "pgup", "delete", "end", "pgdn", "up", "left", "down", "right"], 166),
    ]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                PanelColumn(title: "Highlight", width: 190) {
                    Row(label: "Color") {
                        ColorPicker("", selection: rgbBinding($model.settings.highlightColor), supportsOpacity: false).labelsHidden()
                        Spacer()
                    }
                    Text("Picked keys keep this color on top of any effect. Click keys in the picture or below.")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("WASD") { model.settings.highlightKeys = "w,a,s,d" }
                        Button("Clear") { model.settings.highlightKeys = "" }
                    }
                    .controlSize(.small)
                }
                ForEach(Self.groups, id: \.0) { g in
                    VLine()
                    PanelColumn(title: g.0, width: g.2) {
                        FlowLayout(spacing: 4) {
                            ForEach(g.1, id: \.self) { name in
                                KeyChip(label: KeyLabels.short(name), on: model.highlighted.contains(name),
                                        tint: Color(model.settings.highlightColor)) {
                                    if let k = KeyMap.entries.first(where: { $0.name == name }) { model.toggleHighlight(k) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .scrollIndicators(.automatic)
        .clipped()
    }
}

/// Lays children out left to right, wrapping onto new rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(width: bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var pts: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            pts.append(CGPoint(x: x, y: y))
            x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return (pts, CGSize(width: maxX, height: y + rowH))
    }
}

// MARK: - Mouse panels

struct MouseLightingPanel: View {
    @ObservedObject var model: MouseModel

    var body: some View {
        HStack(spacing: 0) {
            PanelColumn(title: "Effect", width: 210) {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(MouseModel.effects, id: \.self) { e in
                            ListChoice(title: e.title, symbol: e.symbol, selected: model.effect == e) {
                                model.effect = e; model.changed()
                            }
                        }
                    }
                }
            }
            VLine()
            PanelColumn(title: "Presets", width: 236) {
                FlowLayout(spacing: 5) {
                    ForEach(MousePreset.all) { p in
                        Button { p.apply(to: model) } label: {
                            HStack(spacing: 5) {
                                Circle().fill(LinearGradient(colors: p.swatch, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 9, height: 9)
                                Text(p.name).font(.system(size: 11))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(p.matches(model) ? Theme.accent.opacity(0.25) : Theme.raised, in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.matches(model) ? Theme.accent : Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VLine()
            PanelColumn(title: "Color") {
                if model.colorCount >= 1 { Row(label: model.colorCount == 2 ? "Color 1" : "Color") { ColorWellRow(color: model.autosaving(\.color1)) } }
                if model.colorCount >= 2 { Row(label: "Color 2") { ColorWellRow(color: model.autosaving(\.color2)) } }
                if model.colorCount == 0 {
                    Text(model.effect == .off ? "Lighting is off." : "This effect cycles through colors on its own.")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
            }
            VLine()
            PanelColumn(title: "Output", width: 250) {
                if model.effect != .off {
                    Row(label: "Brightness") {
                        Picker("", selection: model.autosaving(\.brightness)) {
                            ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
                    }
                    if model.effect != .static {
                        Row(label: "Speed") {
                            Picker("", selection: model.autosaving(\.speed)) {
                                Text("Slow").tag(1); Text("Normal").tag(2); Text("Fast").tag(3)
                            }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
                        }
                    }
                }
            }
        }
        .disabled(!model.connected)
    }
}

struct MousePerformancePanel: View {
    @ObservedObject var model: MouseModel
    @ObservedObject var scroll: ScrollReverser

    var body: some View {
        HStack(spacing: 0) {
            PanelColumn(title: "DPI Stages", width: 380) {
                VStack(spacing: 3) {
                    ForEach(model.dpis.indices, id: \.self) { i in
                        let active = model.activeStage == i
                        HStack(spacing: 10) {
                            Button { model.switchStage(i) } label: {
                                Image(systemName: active ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(active ? Theme.accent : Theme.faint)
                            }
                            .buttonStyle(.plain).help("Make this the active stage")
                            Text("Stage \(i + 1)").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 52, alignment: .leading)
                            TextField("", value: model.autosaving(\.dpis[i]), format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder).frame(width: 70).controlSize(.small)
                                .multilineTextAlignment(.trailing)
                            Stepper("", value: model.autosaving(\.dpis[i]), in: 100...12000, step: 100).labelsHidden().controlSize(.small)
                            Text("DPI").font(.system(size: 11)).foregroundStyle(Theme.faint)
                            Spacer()
                            Button { model.removeStage(i) } label: { Image(systemName: "xmark").font(.system(size: 10)) }
                                .buttonStyle(.plain).foregroundStyle(Theme.faint).disabled(model.dpis.count <= 1)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(active ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: Theme.radius))
                    }
                    HStack {
                        Button { model.addStage() } label: { Label("Add Stage", systemImage: "plus") }
                            .controlSize(.small).disabled(model.dpis.count >= 6)
                        Spacer()
                    }
                    .padding(.top, 4)
                }
            }
            .disabled(!model.connected)
            VLine()
            PanelColumn(title: "Scrolling") {
                Row(label: "Reverse wheel") {
                    Toggle("", isOn: $scroll.enabled).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    Spacer()
                }
                Text("Flips only the Model O's scroll wheel while it's plugged in. Your trackpad keeps macOS's natural scrolling.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                StatusDot(text: scroll.statusText, ok: scroll.active)
                if scroll.needsPermission {
                    Button("Grant Accessibility…") { scroll.requestPermission() }.controlSize(.small)
                }
            }
            VLine()
            PanelColumn(title: "Device", width: 220) {
                Row(label: "Status") { Text(model.status).font(.system(size: 12)) }
                Row(label: "Firmware") { Text(model.firmware.isEmpty ? "—" : model.firmware).font(.system(size: 12)) }
                Row(label: "Saving") { Text("Automatic").font(.system(size: 12)) }
                Button("Reload from Mouse") { model.load() }.controlSize(.small).disabled(model.busy)
            }
        }
    }
}

// MARK: - Settings

struct SettingsPane: View {
    @ObservedObject private var lightsOff = LightsOffWatcher.shared
    @ObservedObject var keyboard: KeyboardModel
    @ObservedObject var scroll: ScrollReverser
    @AppStorage(MainWindow.openOnLaunchKey) private var openOnLaunch = true
    @State private var tick = 0

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open RigBar at login", isOn: Binding(get: { keyboard.launchAtLogin }, set: { keyboard.setLaunchAtLogin($0) }))
                Toggle("Show this window when RigBar starts", isOn: $openOnLaunch)
                Toggle("Turn lights off when the Mac sleeps or locks", isOn: $lightsOff.enabled)
                if let err = keyboard.loginError { Text(err).foregroundStyle(.red) }
            }
            Section("Permissions") {
                LabeledContent("Input Monitoring") {
                    HStack {
                        StatusDot(text: Permissions.inputMonitoringGranted ? "Allowed" : "Not allowed", ok: Permissions.inputMonitoringGranted)
                        Button("Open Settings") { Permissions.openInputMonitoringSettings() }.controlSize(.small)
                    }
                }
                LabeledContent("Accessibility") {
                    HStack {
                        StatusDot(text: Permissions.accessibilityGranted ? "Allowed" : "Not allowed", ok: Permissions.accessibilityGranted)
                        Button("Open Settings") { Permissions.openAccessibilitySettings() }.controlSize(.small)
                    }
                }
                Text("Input Monitoring lets RigBar reach the Model O and see key presses for Reactive and Ripple. Accessibility lets it flip the scroll wheel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
                LabeledContent("Devices", value: "HyperX Alloy Origins Core · Glorious Model O (wired)")
                Button("Quit RigBar") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .id(tick)
        .onAppear { tick += 1 }
    }
}

extension MouseEffect {
    var symbol: String {
        switch self {
        case .off: "lightbulb.slash"; case .static: "circle.fill"; case .breathing: "lungs.fill"; case .rainbow: "rainbow"
        case .wave: "water.waves"; case .spectrumCycle: "arrow.triangle.2.circlepath"; case .spectrumBreathing: "circle.hexagongrid.fill"
        case .tail: "wind"; case .rave: "bolt.fill"; case .epilepsy: "light.beacon.max"
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Ready-made looks for the Model O, built from its own firmware effects.
struct MousePreset: Identifiable {
    let name: String
    let effect: MouseEffect
    let c1: RGB, c2: RGB
    let brightness: Int, speed: Int
    var id: String { name }

    var swatch: [Color] {
        switch effect {
        case .rainbow, .wave, .spectrumCycle, .spectrumBreathing, .tail: [.red, .yellow, .green, .cyan, .blue, .purple]
        case .off: [Color(white: 0.2), Color(white: 0.2)]
        case .rave: [Color(c1), Color(c2)]
        default: [Color(c1), Color(c1)]
        }
    }

    @MainActor func apply(to m: MouseModel) {
        m.effect = effect; m.color1 = c1; m.color2 = c2; m.brightness = brightness; m.speed = speed
        m.changed()
    }
    @MainActor func matches(_ m: MouseModel) -> Bool {
        guard m.effect == effect, m.brightness == brightness else { return false }
        switch effect {
        case .static: return m.color1 == c1
        case .breathing: return m.color1 == c1 && m.speed == speed
        case .rave: return m.color1 == c1 && m.color2 == c2 && m.speed == speed
        case .off: return true
        default: return m.speed == speed
        }
    }

    private static func P(_ n: String, _ e: MouseEffect, _ a: String = "ffffff", _ b: String = "000000", br: Int = 4, sp: Int = 2) -> MousePreset {
        MousePreset(name: n, effect: e, c1: try! RGB(parsing: a), c2: try! RGB(parsing: b), brightness: br, speed: sp)
    }

    static let all: [MousePreset] = [
        P("Snow", .static, "ffffff"),
        P("Ice", .static, "6fd6ff"),
        P("Toxic", .static, "39ff14"),
        P("Sakura", .breathing, "ff6fb5", sp: 1),
        P("Ember", .breathing, "ff4a00", sp: 2),
        P("Deep Sea", .breathing, "0050ff", sp: 1),
        P("Synthwave", .rave, "ff00c8", "00e5ff", sp: 1),
        P("Police", .rave, "ff0000", "0033ff", sp: 3),
        P("Rainbow Glide", .rainbow, sp: 1),
        P("Party", .wave, sp: 3),
        P("Chill Spectrum", .spectrumCycle, br: 3, sp: 1),
        P("Comet", .tail, sp: 3),
        P("Lava Lamp", .spectrumBreathing, br: 3, sp: 1),
        P("Stealth", .off),
    ]
}
