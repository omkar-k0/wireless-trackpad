import SwiftUI

/// Colours and options for the pad, with a live preview of the surface at the top.
struct CustomiseView: View {
    @ObservedObject var model: PadThemeModel
    var macName: String
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PadPreview(theme: model.theme, macName: macName)
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section("Themes") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(PadTheme.presets, id: \.name) { preset in
                                presetButton(preset.name, preset.theme)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                Section("Colours") {
                    colorRow("Surface", \.surface)
                    colorRow("Border", \.border)
                    colorRow("Touch circles", \.accent)
                    colorRow("Background", \.backdrop)
                }
                Section("Shape") {
                    sliderRow("Corner radius", \.cornerRadius, PadTheme.cornerRadiusRange, "%.0f pt")
                    sliderRow("Border width", \.borderWidth, PadTheme.borderWidthRange, "%.1f pt")
                }
                Section {
                    Toggle("Show touch circles", isOn: $model.theme.showsTouches)
                        .accessibilityIdentifier("toggleTouches")
                    Toggle("Show connection and latency", isOn: $model.theme.showsInfo)
                        .accessibilityIdentifier("toggleInfo")
                }
                Section {
                    Button("Reset to Default", role: .destructive) { model.reset() }
                        .accessibilityIdentifier("resetTheme")
                }
            }
            .navigationTitle("Customise Pad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone).accessibilityIdentifier("customiseDone")
                }
            }
        }
    }

    private func presetButton(_ name: String, _ theme: PadTheme) -> some View {
        let selected = model.theme.looks(like: theme)
        return Button {
            model.theme = model.theme.applying(preset: theme)
        } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.surface.color)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.border.color, lineWidth: 2))
                    .overlay(Circle().fill(theme.accent.color.opacity(0.6)).frame(width: 14, height: 14))
                    .padding(5)
                    .background(theme.backdrop.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 3 : 1))
                    .frame(width: 64, height: 84)
                Text(name).font(.caption).foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("preset-\(name)")
    }

    private func colorRow(_ title: String, _ path: WritableKeyPath<PadTheme, HexColor>) -> some View {
        ColorPicker(selection: Binding(
            get: { model.theme[keyPath: path].color },
            set: { model.theme[keyPath: path] = HexColor(UIColor($0)) }
        ), supportsOpacity: false) {
            HStack {
                Text(title)
                Spacer()
                Text(model.theme[keyPath: path].hex).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }

    private func sliderRow(_ title: String, _ path: WritableKeyPath<PadTheme, Double>, _ range: ClosedRange<Double>, _ format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, model.theme[keyPath: path])).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { model.theme[keyPath: path] }, set: { model.theme[keyPath: path] = $0 }), in: range)
        }
    }
}

/// A small drawing of the pad: backdrop, surface, border, two touch circles and the info lines.
struct PadPreview: View {
    let theme: PadTheme
    let macName: String

    var body: some View {
        GeometryReader { geo in
            let scale = min(1, geo.size.width / 390)
            ZStack {
                theme.backdrop.color
                RoundedRectangle(cornerRadius: theme.cornerRadius * scale, style: .continuous)
                    .fill(theme.surface.color)
                    .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius * scale, style: .continuous)
                        .strokeBorder(theme.border.color, lineWidth: theme.borderWidth))
                    .padding(12)
                if theme.showsTouches {
                    touch.position(x: geo.size.width * 0.38, y: geo.size.height * 0.42)
                    touch.position(x: geo.size.width * 0.6, y: geo.size.height * 0.5)
                }
                if theme.showsInfo {
                    VStack(spacing: 1) {
                        Text("\(macName) · Connected")
                        Text("RTT p50 – ms · p95 – ms · p99 – ms")
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.labelColor.color.opacity(0.55))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 22)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pad preview")
        .accessibilityIdentifier("padPreview")
    }

    private var touch: some View {
        Circle().fill(theme.accent.color.opacity(0.22))
            .overlay(Circle().strokeBorder(theme.accent.color.opacity(0.7), lineWidth: 1.5))
            .frame(width: PadView.touchDiameter * 0.8, height: PadView.touchDiameter * 0.8)
    }
}
