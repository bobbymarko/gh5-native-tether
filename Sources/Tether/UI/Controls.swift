import SwiftUI

/// The column of controls left of the picture: camera values at the top, tools in a grid, the shutter at the bottom.
struct ControlRail: View {
    @EnvironmentObject var model: AppModel
    static let width: CGFloat = 136

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsList()
            Spacer(minLength: 24)
            LazyVGrid(columns: [GridItem(.fixed(40), spacing: 16), GridItem(.fixed(40))], alignment: .leading, spacing: 14) {
                LUTMenu()
                OverlaysMenu()
                IconButton(symbol: "scope", active: model.peaking, help: "Focus peaking (P)") {
                    model.peaking.toggle()
                }
                IconButton(symbol: model.camera.isLocked ? "lock.fill" : "lock.open", active: model.camera.isLocked,
                           help: model.camera.isLocked ? "Unlock settings (⌘L)" : "Lock settings so the camera can't drift (⌘L)") {
                    model.toggleLock()
                }
                .disabled(!model.camera.isLive)
                IconButton(symbol: "eyedropper", active: model.pickingGrayCard || model.balancing,
                           help: "White balance from a gray card (W)") {
                    model.startGrayCard()
                }
                .disabled(!model.camera.isLive)
                IconButton(symbol: "square.stack.3d.down.forward", active: model.showStackPanel || model.stack.isRunning,
                           help: "Focus stacking") {
                    model.showStackPanel.toggle()
                }
                ZoomButton(zoom: model.zoom) { model.cycleZoom() }
                IconButton(symbol: "folder", help: "Show photos in Finder") {
                    model.session.revealFolder()
                }
            }
            ShutterButton(enabled: model.camera.isLive) { model.capture() }
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
        }
        .padding(.top, Layout.titleBarInset)
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Theme.chrome)
    }
}

enum Layout {
    /// Room for the window's close, minimize and zoom buttons above the left columns.
    static let titleBarInset: CGFloat = 40
    /// Coordinate space of the whole window, shared by the settings list and its scrubber.
    static let space = "window"
}

/// Focus stacking, in one line: mark near and far, choose how many shots, shoot.
struct StackPanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let stack = model.stack
        HStack(spacing: 18) {
            if !stack.isRunning, let mode = model.camera.focusMode, mode != Focus.manual {
                Text("Set the camera's focus lever to MF to focus stack").foregroundStyle(Theme.text)
            } else if let current = stack.current {
                Text("Shot \(current) of \(stack.shots)").foregroundStyle(Theme.text)
                textButton("Stop", accent: true) { model.toggleStack() }
            } else {
                textButton(stack.near == nil ? "Set near" : "Near ✓", accent: stack.near != nil) { model.markStackNear() }
                    .help("Focus on the nearest part of the subject, then click (or Camera ▸ Mark Stack Near Point)")
                textButton(stack.far == nil ? "Set far" : "Far ✓", accent: stack.far != nil) { model.markStackFar() }
                    .help("Focus on the farthest part, then click")
                HStack(spacing: 8) {
                    textButton("−") { stack.shots = max(2, stack.shots - 1) }
                    Text("\(stack.shots) shots").foregroundStyle(Theme.text)
                    textButton("+") { stack.shots = min(200, stack.shots + 1) }
                }
                if let depth = stack.depth, let spacing = stack.spacing {
                    Text("\(depth) steps, every \(spacing < 10 && spacing != spacing.rounded() ? String(format: "%.1f", spacing) : String(Int(spacing.rounded())))")
                        .foregroundStyle(Theme.textSecondary)
                        .help("Focus steps from near to far, and between shots. Fewer steps between shots means more overlap.")
                }
                textButton("Shoot stack", accent: stack.near != nil && stack.far != nil) { model.toggleStack() }
                    .disabled(stack.near == nil || stack.far == nil)
            }
        }
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glass(in: Capsule())
    }

    private func textButton(_ title: String, accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).foregroundStyle(accent ? Theme.accent : Theme.text)
                .padding(.horizontal, 4).padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -4).padding(.vertical, -4)
    }
}

/// Where each value sits in the settings list, so its scrubber can open level with it.
struct SettingAnchorKey: PreferenceKey {
    static var defaultValue: [SettingKind: CGFloat] = [:]
    static func reduce(value: inout [SettingKind: CGFloat], nextValue: () -> [SettingKind: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Camera values in plain text, one per line: f/2.8, 1/125, ISO 400, ±0, 5500K, then status and the LUT name.
/// Click a value to adjust it.
struct SettingsList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let locked = model.camera.isLocked
        VStack(alignment: .leading, spacing: 10) {
            ForEach(SettingKind.allCases) { kind in
                if let state = model.camera.settings[kind] {
                    let active = model.activeSetting == kind
                    let enabled = state.isAdjustable && !locked
                    Button {
                        model.activeSetting = active ? nil : kind
                    } label: {
                        Text(label(kind, state))
                            .foregroundStyle(active ? Theme.accent : (enabled || locked ? Theme.text : Theme.textSecondary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .help(locked ? "Settings are locked (⌘L)"
                          : state.isAdjustable ? "\(kind.title) (click, then ↑/↓)" : "\(kind.title) can't be changed in the camera's current mode")
                    .background(GeometryReader { g in
                        Color.clear.preference(key: SettingAnchorKey.self, value: [kind: g.frame(in: .named(Layout.space)).midY])
                    })
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                if locked {
                    Label("Locked", systemImage: "lock.fill")
                        .foregroundStyle(Theme.textSecondary)
                        .help("Settings are locked (⌘L)")
                }
                if let mode = model.camera.focusMode, let name = Focus.modeName(mode) {
                    Text(name)
                        .foregroundStyle(Theme.textSecondary)
                        .help(mode == Focus.manual
                              ? "Manual focus: click the picture to focus there. [ and ] move focus, ⇧ for bigger steps."
                              : "Autofocus: click the picture to run AF at the camera's AF area.")
                }
                if model.camera.exposureLocked { Text("AE-L").foregroundStyle(Theme.accent).help("Exposure locked (E)") }
                if model.camera.focusLocked { Text("AF-L").foregroundStyle(Theme.accent).help("Focus locked (F)") }
                if let battery = model.camera.batteryLevel, battery <= 20 {
                    Text("Battery \(battery)%")
                        .foregroundStyle(Color(red: 1, green: 0.35, blue: 0.3))
                        .help("Camera battery is low")
                }
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                ModeLabel(name: model.luts.selectedName)
                if !model.naming.slug.isEmpty {
                    Button { model.naming.ask() } label: {
                        Text(model.naming.slug.uppercased())
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                    }
                    .buttonStyle(.plain)
                    .help("Photos are named after this product (⌘N to change)")
                }
            }
            .padding(.top, 8)
        }
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .labelStyle(.titleOnly)
    }

    private func label(_ kind: SettingKind, _ state: SettingState) -> String {
        let text = SettingFormat.label(kind, state.current)
        guard kind == .whiteBalance, !model.camera.fineTune.isZero else { return text }
        return text + " " + model.camera.fineTune.label
    }
}

/// A vertical strip of a setting's values over the picture's left edge. It opens with the current value level with
/// the value in the list, and keeps it there as it changes, so nearby values are a short move away.
struct SettingScrubber: View {
    @EnvironmentObject var model: AppModel
    let kind: SettingKind
    let state: SettingState
    /// Center of the clicked value, in the window's coordinate space.
    let anchorY: CGFloat?

    private static let visibleHeight: CGFloat = 360

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let y = anchorY ?? height / 2
            let anchor = UnitPoint(x: 0, y: height > 0 ? y / height : 0.5)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(state.options, id: \.self) { value in
                            Text(SettingFormat.label(kind, value))
                                .font(.system(size: 13, weight: value == state.current ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(value == state.current ? Theme.accent : Theme.text.opacity(0.75))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(value)
                                .contentShape(Rectangle())
                                .onTapGesture { model.camera.set(kind, to: value) }
                        }
                    }
                    // Room above and below so any value can sit level with any anchor.
                    .padding(.vertical, height)
                    .padding(.horizontal, 16)
                }
                .onAppear { proxy.scrollTo(state.current, anchor: anchor) }
                .onChange(of: state.current) {
                    withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo(state.current, anchor: anchor) }
                }
            }
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                       .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.visibleHeight)
                    .position(x: geo.size.width / 2, y: y)
            }
        }
        .frame(width: 110)
        .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
    }
}

/// White balance fine-tune, laid out like the camera's: green at the top, magenta at the bottom,
/// blue on the left, amber on the right. Click or drag to set; ⇧ + arrows nudge; double-click resets.
struct FineTunePad: View {
    @EnvironmentObject var model: AppModel
    static let size: CGFloat = 112
    private let steps = CGFloat(FineTune.range.upperBound)

    var body: some View {
        let ft = model.camera.fineTune
        let unit = (Self.size - 24) / (2 * steps)
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: Self.size / 2, y: 12)); p.addLine(to: CGPoint(x: Self.size / 2, y: Self.size - 12))
                p.move(to: CGPoint(x: 12, y: Self.size / 2)); p.addLine(to: CGPoint(x: Self.size - 12, y: Self.size / 2))
            }
            .stroke(Theme.text.opacity(0.18), lineWidth: 1)
            axisLabel("G").position(x: Self.size / 2, y: 6)
            axisLabel("M").position(x: Self.size / 2, y: Self.size - 6)
            axisLabel("B").position(x: 5, y: Self.size / 2)
            axisLabel("A").position(x: Self.size - 5, y: Self.size / 2)
            Circle()
                .fill(Theme.accent)
                .frame(width: 9, height: 9)
                .position(x: Self.size / 2 + CGFloat(-ft.ab) * unit, y: Self.size / 2 - CGFloat(ft.gm) * unit)
                .animation(.smooth(duration: 0.15), value: ft)
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            let x = Int(((g.location.x - Self.size / 2) / unit).rounded())
            let y = Int(((Self.size / 2 - g.location.y) / unit).rounded())
            let clamp = { (v: Int) in min(max(v, FineTune.range.lowerBound), FineTune.range.upperBound) }
            model.camera.setFineTune(FineTune(ab: clamp(-x), gm: clamp(y)))
        })
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.camera.setFineTune(FineTune()) })
        .glass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .help("White balance fine-tune: drag, or ⇧ + arrow keys. Double-click to reset.")
    }

    private func axisLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.textSecondary)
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
            .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
    }
}
