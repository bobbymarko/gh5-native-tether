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
            HStack(spacing: 10) {
                RailCircle(symbol: "square.on.square.dashed", active: model.anyOverlay)
                Text(summary.isEmpty ? "Overlays" : summary)
                    .foregroundStyle(summary.isEmpty ? Theme.textSecondary : Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Overlays: grid, ghost, crop guides, template")
    }

    /// The overlays that are on, by name: "Grid · 1:1".
    private var summary: String {
        var names: [String] = []
        if model.showGrid { names.append("Grid") }
        if model.cropRatio != .none { names.append(model.cropRatio.title) }
        if model.marginGuide > 0 { names.append("\(model.marginGuide)%") }
        if model.showGhost { names.append("Ghost") }
        if model.showTemplate { names.append("Template") }
        return names.joined(separator: " · ")
    }
}

/// Red, green and blue histograms drawn on top of each other; where they overlap they add up to white.
struct HistogramView: View {
    let histogram: Histogram

    var body: some View {
        Canvas { ctx, size in
            ctx.blendMode = .plusLighter
            // Scale to a high percentile rather than the peak, so one spike (a white backdrop) doesn't flatten the rest.
            let all = (histogram.red + histogram.green + histogram.blue).sorted()
            let top = max(all[Int(Double(all.count - 1) * 0.97)], 1e-6)
            for (values, color) in [(histogram.red, Color(red: 1, green: 0.25, blue: 0.25)),
                                    (histogram.green, Color(red: 0.25, green: 1, blue: 0.3)),
                                    (histogram.blue, Color(red: 0.3, green: 0.5, blue: 1))] {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                let step = size.width / CGFloat(values.count - 1)
                for (i, v) in values.enumerated() {
                    let h = min(CGFloat(v / top), 1) * size.height
                    path.addLine(to: CGPoint(x: CGFloat(i) * step, y: size.height - h))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                ctx.fill(path, with: .color(color.opacity(0.75)))
            }
        }
        .frame(width: 176, height: 64)
        .padding(10)
        .glass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// "R 182  G 180  B 185" beside the pointer.
struct ReadoutLabel: View {
    let rgb: (Int, Int, Int)

    var body: some View {
        HStack(spacing: 8) {
            Text("R \(rgb.0)")
            Text("G \(rgb.1)")
            Text("B \(rgb.2)")
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .foregroundStyle(Theme.text)
        .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
        .fixedSize()
        .allowsHitTesting(false)
    }
}
