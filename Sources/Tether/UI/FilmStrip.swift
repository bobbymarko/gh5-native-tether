import SwiftUI

/// Session photos down the right edge, edge to edge. The last item, at the bottom, is always the live view.
/// Selection is shown only by opacity: the active item is at full strength, the rest are dimmed.
struct FilmStrip: View {
    @EnvironmentObject var model: AppModel

    static let width: CGFloat = 112
    static let tileHeight: CGFloat = width * 3 / 4

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(model.session.shots, id: \.key) { shot in
                        ShotTile(shot: shot, active: !shot.id.isEmpty && model.session.selectedID == shot.id)
                            .id(shot.key)
                            .onTapGesture { if !shot.id.isEmpty { select(shot.id) } }
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    LiveTile(image: model.liveThumb, active: model.session.selectedID == nil)
                        .id("live")
                        .onTapGesture { select(nil) }
                }
                .animation(.smooth(duration: 0.25), value: model.session.shots.map(\.key))
            }
            .onChange(of: model.session.shots.count) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo("live", anchor: .bottom) }
            }
            .onChange(of: model.session.selectedID) {
                withAnimation(.smooth(duration: 0.25)) {
                    if let key = model.session.selectedShot?.key { proxy.scrollTo(key) } else { proxy.scrollTo("live") }
                }
            }
        }
        .defaultScrollAnchor(.bottom)
        .padding(.top, Layout.titleBarInset)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Theme.chrome)
    }

    private func select(_ id: String?) {
        withAnimation(.smooth(duration: 0.25)) { model.session.selectedID = id }
    }
}

private struct Tile<Content: View>: View {
    let active: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: FilmStrip.width, height: FilmStrip.tileHeight)
            .clipped()
            .opacity(active ? 1 : 0.45)
            .contentShape(Rectangle())
            .animation(.smooth(duration: 0.25), value: active)
    }
}

struct ShotTile: View {
    let shot: SessionStore.Shot
    let active: Bool
    /// When the thumbnail arrived, while it materializes; nil before and after.
    @State private var revealStart: Date?
    @State private var waited = false

    var body: some View {
        // A shot still on its way is shown at full strength, so the goo reads as "coming".
        Tile(active: active || shot.thumb == nil || revealStart != nil) {
            ZStack {
                Color.white.opacity(0.04)
                if let thumb = shot.thumb {
                    let image = Image(decorative: thumb, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    if let start = revealStart {
                        Materialize(image: image, start: start, seed: shot.key.hashValue)
                    } else {
                        image
                    }
                } else {
                    Goo(seed: shot.key.hashValue)
                }
                if shot.rating == Sidecar.reject {
                    Color.black.opacity(0.55)
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.text)
                } else if shot.rating > 0 {
                    VStack {
                        Spacer()
                        HStack(spacing: 1) {
                            ForEach(0..<shot.rating, id: \.self) { _ in
                                Image(systemName: "star.fill").font(.system(size: 8, weight: .semibold))
                            }
                            Spacer()
                        }
                        .foregroundStyle(Theme.accent)
                        .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
                        .padding(6)
                    }
                }
            }
        }
        .help(shot.id.isEmpty ? "Taking photo…" : shot.displayName)
        .onAppear { waited = shot.thumb == nil }
        .onChange(of: shot.thumb == nil) { _, missing in
            // Materialize only when a thumbnail first arrives for a tile that was waiting, not on a LUT change.
            guard !missing, waited else { return }
            waited = false
            let start = Date()
            revealStart = start
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(MaterializeTiming.duration * 1_000_000_000))
                if revealStart == start { revealStart = nil }
            }
        }
    }
}

struct LiveTile: View {
    let image: CGImage?
    let active: Bool

    var body: some View {
        Tile(active: active) {
            ZStack {
                Color.black
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
        }
        .help("Live view (Esc)")
    }
}

/// Blobs drifting and merging like liquid while a photo is on its way: blurred circles cut at half their alpha,
/// so nearby ones join. An off-white layer and a fainter accent one move at different speeds.
struct Goo: View {
    let seed: Int

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                GooField.draw(in: &context, size: size, t: t, seed: seed, layer: 0,
                              color: Theme.text.opacity(0.16), radius: { _ in 1 })
                GooField.draw(in: &context, size: size, t: t * 0.7, seed: seed &+ 7, layer: 1,
                              color: Theme.accent.opacity(0.22), radius: { _ in 0.8 })
            }
        }
        // Heavily softened so it reads as mist rather than shapes.
        .blur(radius: 9)
    }
}

enum MaterializeTiming { static let duration = 1.1 }

/// A thumbnail growing in through goo: blobs swell and merge until they cover the tile, while the picture
/// sharpens and the waiting goo fades.
struct Materialize<Picture: View>: View {
    let image: Picture
    let start: Date
    let seed: Int

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let raw = min(max(timeline.date.timeIntervalSince(start) / MaterializeTiming.duration, 0), 1)
            let p = 1 - pow(1 - raw, 3)    // ease out
            ZStack {
                Goo(seed: seed).opacity(1 - p)
                image
                    .blur(radius: (1 - p) * 6)
                    .mask {
                        Canvas { context, size in
                            // The last stretch fills whatever corners the blobs haven't reached.
                            if p > 0.9 { context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity((p - 0.9) * 10))) }
                            GooField.draw(in: &context, size: size, t: t, seed: seed, layer: 2, color: .white) { i in
                                // Each blob starts a little later, then grows past the tile's size.
                                let local = min(max((p - Double(i) * 0.06) / 0.55, 0), 1)
                                return local * 2.6
                            }
                        }
                        .blur(radius: (1 - p) * 10)
                    }
            }
        }
    }
}

enum GooField {
    static let count = 7

    static func draw(in context: inout GraphicsContext, size: CGSize, t: Double, seed: Int, layer: Int,
                     color: Color, radius: (Int) -> Double) {
        context.drawLayer { layerContext in
            layerContext.addFilter(.alphaThreshold(min: 0.5, color: color))
            layerContext.addFilter(.blur(radius: size.height * 0.11))
            layerContext.drawLayer { blobs in
                var rng = UInt64(bitPattern: Int64(seed)) &+ UInt64(layer) &* 0x9E37_79B9_7F4A_7C15
                func next() -> Double {
                    rng = rng &* 6364136223846793005 &+ 1442695040888963407
                    return Double(rng >> 11) / Double(1 << 53)
                }
                let base = size.height * 0.26
                for i in 0..<count {
                    let speed = 0.35 + next() * 0.5
                    let phase = next() * .pi * 2
                    let cx = size.width * (0.15 + next() * 0.7)
                    let cy = size.height * (0.15 + next() * 0.7)
                    let x = cx + cos(t * speed + phase) * size.width * 0.22
                    let y = cy + sin(t * speed * 1.3 + phase * 0.7) * size.height * 0.24
                    let r = base * (0.7 + next() * 0.6) * radius(i)
                    guard r > 0.5 else { continue }
                    blobs.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
                }
            }
        }
    }
}
