import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    /// Full screen hides the window's close, minimize and zoom buttons, so the sidebar button moves into the corner.
    @State private var fullScreen = false
    /// Vertical center of each value in the settings list, so its scrubber can open level with it.
    @State private var anchors: [SettingKind: CGFloat] = [:]

    private var reviewing: Bool { model.session.selectedID != nil }

    private var gridAspect: CGFloat {
        let size = reviewing ? (model.reviewSize ?? .zero) : model.rotation.apply(to: model.camera.liveSize)
        return size.width > 0 && size.height > 0 ? size.width / size.height : 4.0 / 3.0
    }

    var body: some View {
        HStack(spacing: 0) {
            if model.showControls {
                ControlRail().transition(.move(edge: .leading))
            }
            ZStack {
                Theme.image

                ZoomCanvas(handle: model.liveCanvas) { model.zoomChanged($0, fromLive: true) }
                    .opacity(reviewing ? 0 : 1)
                ZoomCanvas(handle: model.reviewCanvas) { model.zoomChanged($0, fromLive: false) }
                    .opacity(reviewing ? 1 : 0)
                    .allowsHitTesting(reviewing)

                if model.cropRatio != .none || model.marginGuide > 0 {
                    GuidesOverlay(crop: model.cropRatio, margin: model.marginGuide)
                        .aspectRatio(gridAspect, contentMode: .fit)
                }
                if model.showGrid {
                    // Thirds of the picture itself, not of the window (which has black bars beside it).
                    GridOverlay()
                        .aspectRatio(gridAspect, contentMode: .fit)
                        .allowsHitTesting(false)
                }

                if model.showHistogram, let histogram = model.histogram, model.camera.isLive || reviewing {
                    VStack {
                        HStack { Spacer(); HistogramView(histogram: histogram) }
                        Spacer()
                    }
                    .padding(16)
                }

                if let readout = model.readout {
                    ReadoutLabel(rgb: readout.rgb)
                        .position(x: readout.at.x + 60, y: readout.at.y + 22)
                }

                if !model.camera.isLive && !reviewing { EmptyState() }

                Color.black
                    .opacity(model.flash ? 0.55 : 0)
                    .allowsHitTesting(false)

                if let toast = model.toast {
                    VStack {
                        ErrorText(message: toast)
                            .padding(.top, 22)
                            .padding(.bottom, 36)
                            .padding(.horizontal, 24)
                            .frame(maxWidth: .infinity)
                            .background(
                                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                            )
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                if let kind = model.activeSetting, let state = model.camera.settings[kind] {
                    HStack(alignment: .top, spacing: 8) {
                        SettingScrubber(kind: kind, state: state, anchorY: anchors[kind])
                        if kind == .whiteBalance {
                            VStack(alignment: .leading, spacing: 12) {
                                GrayCardButton()
                                FineTunePad()
                            }
                            .offset(y: max(12, (anchors[kind] ?? 0) - FineTunePad.size / 2))
                        }
                        Spacer(minLength: 0)
                    }
                    // A soft dark fade from the left edge keeps the values legible over bright subjects.
                    .background(alignment: .leading) {
                        LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: kind == .whiteBalance ? 360 : 220)
                            .allowsHitTesting(false)
                    }
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                }

                if model.showStackPanel || model.stack.isRunning {
                    VStack {
                        Spacer()
                        StackPanel().padding(.bottom, 24)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .clipped()
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): model.hover(at: location)
                case .ended: model.hover(at: nil)
                }
            }
            .animation(.smooth(duration: 0.2), value: model.activeSetting)
            .animation(.smooth(duration: 0.2), value: model.showStackPanel)

            if model.showStrip {
                FilmStrip().transition(.move(edge: .trailing))
            }
        }
        .animation(.smooth(duration: 0.25), value: model.showControls)
        .animation(.smooth(duration: 0.25), value: model.showStrip)
        // Sidebar buttons, like a Mac app's: beside the window buttons, and at the top right.
        .overlay(alignment: .topLeading) {
            SidebarButton(symbol: "sidebar.left", help: model.showControls ? "Hide controls (⌥⌘S)" : "Show controls (⌥⌘S)") {
                model.showControls.toggle()
            }
            .padding(.leading, fullScreen ? 10 : 78)
            .padding(.top, 5)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in fullScreen = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in fullScreen = false }
        .overlay(alignment: .topTrailing) {
            SidebarButton(symbol: "sidebar.right", help: model.showStrip ? "Hide film strip (⌥⌘F)" : "Show film strip (⌥⌘F)") {
                model.showStrip.toggle()
            }
            .padding(.trailing, 10)
            .padding(.top, 5)
        }
        .coordinateSpace(name: Layout.space)
        .onPreferenceChange(SettingAnchorKey.self) { anchors = $0 }
        .background(Theme.chrome)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }
}

struct GridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                for i in 1...2 {
                    let x = geo.size.width * CGFloat(i) / 3
                    let y = geo.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.25), lineWidth: 0.5)
        }
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 6)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Turn the camera on and plug it in over USB.\nQuit LUMIX Tether first if it's open.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var title: String {
        if case .connecting(let name) = model.camera.state { return "Connecting to \(name)…" }
        return "Connect your LUMIX"
    }
}

/// A plain icon button in the window's top corners, like the sidebar buttons in a Mac app's toolbar.
struct SidebarButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
                .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
                .frame(width: 28, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
