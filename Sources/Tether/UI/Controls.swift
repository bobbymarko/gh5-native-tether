import SwiftUI

/// iOS Camera–style controls: glass icons either side of a big white shutter, mode label above.
struct ShootingControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            ModeLabel(name: model.luts.selectedName)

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
    }
}

struct ModeLabel: View {
    let name: String?

    var body: some View {
        Text((name ?? "No LUT").uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(name == nil ? Theme.textSecondary : Theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glass(in: Capsule())
            .animation(.smooth(duration: 0.25), value: name)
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

/// Top-center status: camera and frame rate, or the photo being reviewed.
struct StatusPill: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            if let shot = model.session.selectedShot, let index = model.session.selectedIndex {
                Text(shot.displayName)
                    .foregroundStyle(Theme.text)
                Text("\(index + 1) of \(model.session.shots.count)")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(title).foregroundStyle(Theme.text)
                if model.camera.isLive {
                    Text("\(model.camera.fps) fps")
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glass(in: Capsule())
    }

    private var title: String {
        switch model.camera.state {
        case .searching: return "No camera"
        case .connecting(let name): return "Connecting to \(name)…"
        case .live(let name): return name
        }
    }

    private var dotColor: Color {
        switch model.camera.state {
        case .searching: return Theme.textSecondary
        case .connecting: return Theme.busy
        case .live: return Theme.ok
        }
    }
}

struct Toast: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.live.opacity(0.22), in: Capsule())
            .glass(in: Capsule())
            .frame(maxWidth: 520)
    }
}
