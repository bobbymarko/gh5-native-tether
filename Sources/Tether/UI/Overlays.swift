import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Crop guides for common product-photo shapes.
enum CropRatio: String, CaseIterable, Identifiable {
    case none, square, fourFive, twoThree, threeTwo, sixteenNine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "No Crop Guide"
        case .square: return "1:1"
        case .fourFive: return "4:5"
        case .twoThree: return "2:3"
        case .threeTwo: return "3:2"
        case .sixteenNine: return "16:9"
        }
    }
    /// Width / height.
    var ratio: CGFloat? {
        switch self {
        case .none: return nil
        case .square: return 1
        case .fourFive: return 4.0 / 5
        case .twoThree: return 2.0 / 3
        case .threeTwo: return 3.0 / 2
        case .sixteenNine: return 16.0 / 9
        }
    }
}

/// Crop and margin guides, drawn over the picture: outside the crop is dimmed, margins are thin lines.
struct GuidesOverlay: View {
    let crop: CropRatio
    let margin: Int   // percent of the cropped area, 0 for none

    var body: some View {
        GeometryReader { geo in
            let full = CGRect(origin: .zero, size: geo.size)
            let area = cropRect(in: full)
            ZStack {
                if crop != .none {
                    Path { p in p.addRect(full); p.addRect(area) }
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                    Path { p in p.addRect(area) }
                        .stroke(Color.white.opacity(0.7), lineWidth: 1)
                }
                if margin > 0 {
                    let inset = area.insetBy(dx: area.width * CGFloat(margin) / 100, dy: area.height * CGFloat(margin) / 100)
                    Path { p in p.addRect(inset) }
                        .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func cropRect(in full: CGRect) -> CGRect {
        guard let r = crop.ratio else { return full }
        var size = CGSize(width: full.height * r, height: full.height)
        if size.width > full.width { size = CGSize(width: full.width, height: full.width / r) }
        return CGRect(x: full.midX - size.width / 2, y: full.midY - size.height / 2, width: size.width, height: size.height)
    }
}

/// Saves and loads the custom overlay template (a PNG with transparency).
enum OverlayTemplate {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tether", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("Overlay.png")
    }

    static func load() -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Asks for a PNG and copies it in. Returns false if cancelled or unreadable.
    @MainActor static func choose() -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.message = "Choose a PNG with transparency, the same shape as the photo (4:3)."
        guard panel.runModal() == .OK, let src = panel.url else { return false }
        try? FileManager.default.removeItem(at: url)
        do { try FileManager.default.copyItem(at: src, to: url) } catch { return false }
        return load() != nil
    }
}

/// The overlays button: grid, ghost, crop and margin guides, and the template.
struct OverlaysMenu: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Menu {
            Toggle("Grid (G)", isOn: $model.showGrid)
            Divider()
            Toggle("Ghost of \(model.pinnedShotID == nil ? "Latest Shot" : "Pinned Shot") (O)", isOn: $model.showGhost)
            Picker("Ghost Opacity", selection: $model.ghostOpacity) {
                ForEach([0.25, 0.4, 0.6], id: \.self) { Text("\(Int($0 * 100))%").tag($0) }
            }
            Button(model.pinnedShotID == nil ? "Pin Shot as Reference (R)" : "Unpin Reference (R)") { model.togglePin() }
                .disabled(model.session.shots.isEmpty)
            Divider()
            Picker("Crop Guide", selection: $model.cropRatio) {
                ForEach(CropRatio.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Margins", selection: $model.marginGuide) {
                Text("No Margins").tag(0)
                Text("5% Margins").tag(5)
                Text("10% Margins").tag(10)
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Template Overlay", isOn: $model.showTemplate)
                .disabled(!model.hasTemplate)
            Button("Choose Template PNG…") { model.chooseTemplate() }
        } label: {
            Image(systemName: "square.on.square.dashed")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(model.anyOverlay ? Theme.accent : Theme.text)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .glass(in: Circle(), interactive: true)
        .help("Overlays: grid, ghost, crop guides, template")
    }
}
