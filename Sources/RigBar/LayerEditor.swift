import SwiftUI

/// Custom keyboard lighting: a stack of layers, each a pattern colored by a
/// palette, limited to a group of keys and blended over the layers below.
struct LayerEditor: View {
    @ObservedObject var model: KeyboardModel
    @State private var selection: UUID?

    private var layers: [Layer] { model.settings.layers }
    private var selectedIndex: Int? {
        guard let id = selection ?? layers.last?.id else { return nil }
        return layers.firstIndex { $0.id == id }
    }

    var body: some View {
        HStack(spacing: 0) {
            stack
            VLine2()
            if let i = selectedIndex {
                LayerInspector(layer: Binding(get: { model.settings.layers[safe: i] ?? Layer() },
                                              set: { if model.settings.layers.indices.contains(i) { model.settings.layers[i] = $0 } }))
            } else {
                PanelColumn(title: "Layer") {
                    Text("Add a layer or pick a preset.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
            }
        }
    }

    // MARK: Stack

    private var stack: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ColumnHeader(title: "Layers")
                Menu {
                    ForEach(LayerPreset.all) { p in
                        Button(p.name) {
                            model.settings.layers = p.layers.map { var l = $0; l.id = UUID(); return l }
                            selection = model.settings.layers.last?.id
                        }
                    }
                } label: { Label("Presets", systemImage: "wand.and.stars").font(.system(size: 11)) }
                .menuStyle(.borderlessButton).fixedSize()
                Menu {
                    ForEach(Pattern.allCases) { p in
                        Button { add(p) } label: { Label(p.title, systemImage: p.symbol) }
                    }
                } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Add a layer")
            }
            ScrollView {
                VStack(spacing: 2) {
                    // Top layer first, the way image editors list them.
                    ForEach(Array(layers.enumerated().reversed()), id: \.element.id) { i, l in row(i, l) }
                }
            }
            Row(label: "Brightness") {
                ValueSlider(value: $model.settings.brightness, range: 0.05...1) { "\(Int($0 * 100))%" }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .frame(width: 270, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ i: Int, _ l: Layer) -> some View {
        let selected = selectedIndex == i
        return HStack(spacing: 8) {
            Button { model.settings.layers[i].enabled.toggle() } label: {
                Image(systemName: l.enabled ? "eye" : "eye.slash").font(.system(size: 11))
                    .foregroundStyle(l.enabled ? Theme.text.opacity(0.8) : Theme.faint).frame(width: 16)
            }
            .buttonStyle(.plain).help(l.enabled ? "Hide layer" : "Show layer")
            swatch(l)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.pattern.title).font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(l.enabled ? Theme.text : Theme.faint)
                Text("\(l.region.title) · \(l.blend.title) · \(Int(l.opacity * 100))%")
                    .font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 4)
            if selected {
                Button { move(i, by: 1) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.plain).disabled(i == layers.count - 1).help("Move up")
                Button { move(i, by: -1) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.plain).disabled(i == 0).help("Move down")
                Button { remove(i) } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).help("Delete layer")
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(Theme.dim)
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(selected ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Theme.accent).frame(width: 2).padding(.vertical, 4) } }
        .contentShape(Rectangle())
        .onTapGesture { selection = l.id }
        .contextMenu {
            Button("Duplicate") { duplicate(i) }
            Button("Move Up") { move(i, by: 1) }.disabled(i == layers.count - 1)
            Button("Move Down") { move(i, by: -1) }.disabled(i == 0)
            Divider()
            Button("Delete", role: .destructive) { remove(i) }
        }
    }

    private func swatch(_ l: Layer) -> some View {
        let stops = (0...6).map { Color(l.palette.color(Double($0) / 6, l.color1, l.color2)) }
        return RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing))
            .frame(width: 22, height: 14)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.15)))
    }

    // MARK: Editing

    private func add(_ p: Pattern) {
        var l = Layer(pattern: p)
        if p == .fire { l.palette = .ember }
        if !model.settings.layers.isEmpty { l.blend = .screen }
        model.settings.layers.append(l)
        selection = l.id
    }
    private func duplicate(_ i: Int) {
        var l = layers[i]; l.id = UUID()
        model.settings.layers.insert(l, at: i + 1)
        selection = l.id
    }
    private func remove(_ i: Int) {
        model.settings.layers.remove(at: i)
        selection = model.settings.layers[safe: max(0, i - 1)]?.id
    }
    private func move(_ i: Int, by d: Int) {
        let j = i + d
        guard model.settings.layers.indices.contains(j) else { return }
        model.settings.layers.swapAt(i, j)
    }
}

/// Settings for one layer, in two columns.
struct LayerInspector: View {
    @Binding var layer: Layer

    var body: some View {
        HStack(spacing: 0) {
            PanelColumn(title: "Look") {
                Row(label: "Pattern") {
                    Picker("", selection: $layer.pattern) {
                        ForEach(Pattern.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }.labelsHidden().controlSize(.small)
                }
                Row(label: "Colors") {
                    Picker("", selection: $layer.palette) {
                        ForEach(Palette.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().controlSize(.small)
                }
                if layer.palette.usesColors >= 1 {
                    Row(label: layer.palette.usesColors == 2 ? "Color 1" : "Color") { ColorWellRow(color: $layer.color1) }
                }
                if layer.palette.usesColors >= 2 {
                    Row(label: "Color 2") { ColorWellRow(color: $layer.color2) }
                }
                Row(label: "Blend") {
                    Picker("", selection: $layer.blend) {
                        ForEach(Blend.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().controlSize(.small)
                }
                Row(label: "Opacity") { ValueSlider(value: $layer.opacity, range: 0...1) { "\(Int($0 * 100))%" } }
            }
            VLine2()
            PanelColumn(title: "Motion & Keys", width: 300) {
                Row(label: "Keys") {
                    Picker("", selection: $layer.region) {
                        ForEach(Region.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().controlSize(.small)
                }
                if layer.region == .custom {
                    Row(label: "Picked") {
                        TextField("w, a, s, d", text: $layer.keys).textFieldStyle(.roundedBorder).controlSize(.small)
                    }
                }
                if layer.pattern != .solid && layer.pattern != .gradient {
                    Row(label: "Speed") { ValueSlider(value: $layer.speed, range: 0.05...2) { String(format: "%.1f×", $0) } }
                }
                if layer.pattern.usesScale {
                    Row(label: "Size") { ValueSlider(value: $layer.scale, range: 0.3...3) { String(format: "%.1f×", $0) } }
                }
                if layer.pattern.usesDirection {
                    Row(label: "Direction") {
                        Picker("", selection: $layer.direction) {
                            ForEach(WaveDirection.allCases) { Image(systemName: $0.symbol).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
                    }
                }
                if layer.pattern.usesDensity {
                    Row(label: "Density") { ValueSlider(value: $layer.density, range: 0.02...0.8) { "\(Int($0 * 100))%" } }
                }
                if layer.pattern.needsTyping {
                    Text("Reacts to typing (needs Input Monitoring).").font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
            }
        }
    }
}

struct VLine2: View { var body: some View { Theme.line.frame(width: 1) } }
