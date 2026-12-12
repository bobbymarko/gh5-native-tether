import SwiftUI

/// iOS Camera–style controls: glass icons either side of a big white shutter, mode label above.
struct ShootingControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            if let kind = model.activeSetting, let state = model.camera.settings[kind] {
                SettingScrubber(kind: kind, state: state)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            SettingsRow()

            HStack(spacing: 0) {
                HStack(spacing: 14) {
                    LUTMenu()
                    IconButton(symbol: "grid", active: model.showGrid, help: "Grid (G)") {
                        model.showGrid.toggle()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)

                ShutterButton(enabled: model.camera.isLive) { model.capture() }
                    .padding(.horizontal, 34)

                HStack(spacing: 14) {
                    ZoomButton(zoom: model.zoom) { model.cycleZoom() }
                    IconButton(symbol: "folder", help: "Show photos in Finder") {
                        model.session.revealFolder()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.bottom, 22)
        .animation(.smooth(duration: 0.2), value: model.activeSetting)
    }
}

/// Camera values in plain text above the shutter: f/2.8  1/125  ISO 400  ±0  5500K, then the LUT name.
/// Click a value to adjust it.
struct SettingsRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 22) {
            ForEach(SettingKind.allCases) { kind in
                if let state = model.camera.settings[kind] {
                    let active = model.activeSetting == kind
                    Button {
                        model.activeSetting = active ? nil : kind
                    } label: {
                        Text(SettingFormat.label(kind, state.current))
                            .foregroundStyle(active ? Theme.accent : (state.isAdjustable ? Theme.text : Theme.textSecondary))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.isAdjustable)
                    .help(state.isAdjustable ? "\(kind.title) (click, then ↑/↓)" : "\(kind.title) can't be changed in the camera's current mode")
                }
            }
            ModeLabel(name: model.luts.selectedName)
        }
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
        .shadow(color: .black.opacity(0.5), radius: 8)
    }
}

/// A horizontal strip of a setting's values, current one centered in the accent color.
struct SettingScrubber: View {
    @EnvironmentObject var model: AppModel
    let kind: SettingKind
    let state: SettingState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(state.options, id: \.self) { value in
                        Text(SettingFormat.label(kind, value))
                            .font(.system(size: 13, weight: value == state.current ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(value == state.current ? Theme.accent : Theme.text.opacity(0.75))
                            .id(value)
                            .contentShape(Rectangle())
                            .onTapGesture { model.camera.set(kind, to: value) }
                    }
                }
                .padding(.horizontal, 280)
                .padding(.vertical, 6)
            }
            .onAppear { proxy.scrollTo(state.current, anchor: .center) }
            .onChange(of: state.current) {
                withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo(state.current, anchor: .center) }
            }
        }
        .frame(width: 560)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                     .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
    }
}

struct ModeLabel: View {
    let name: String?

    var body: some View {
        Text((name ?? "No LUT").uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Theme.textSecondary)
            .help("LUT (⌘0–⌘9)")
    }
}

struct ShutterButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(ShutterStyle())
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.4)
            .help("Take photo (Space)")
            .accessibilityLabel("Take photo")
    }
}

private struct ShutterStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white, lineWidth: 4)
                .frame(width: 78, height: 78)
            Circle()
                .fill(Color.white)
                .frame(width: 62, height: 62)
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 10, y: 2)
        .contentShape(Circle())
        .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    var active = false
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(active ? Theme.accent : Theme.text)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(in: Circle(), interactive: true)
        .help(help)
    }
}

struct ZoomButton: View {
    let zoom: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(zoom > 1.01 ? Theme.accent : Theme.text)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(in: Circle(), interactive: true)
        .help("Zoom to check focus (Z). Pinch, ⌥-scroll or double-click the image too.")
    }

    private var label: String {
        let rounded = (zoom * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }
}

struct LUTMenu: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Menu {
            Picker("LUT", selection: Binding(
                get: { model.luts.selectedID ?? "none" },
                set: { model.luts.select($0 == "none" ? nil : $0) }
            )) {
                Text("No LUT").tag("none")
                ForEach(model.luts.items) { item in
                    Text(item.name).tag(item.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Import .cube LUT…") { model.luts.importLUT() }
            Button("Show LUT Folder") { model.luts.revealFolder() }
        } label: {
            Image(systemName: "camera.filters")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(model.luts.selectedID == nil ? Theme.text : Theme.accent)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .glass(in: Circle(), interactive: true)
        .help("LUT")
    }
}

/// A brief error message: plain text, no capsule. The scrim behind it is drawn by ContentView.
struct ErrorText: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 560)
            .shadow(color: .black.opacity(0.6), radius: 4)
    }
}
