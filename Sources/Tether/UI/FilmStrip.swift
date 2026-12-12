import SwiftUI

/// Session photos along the bottom, edge to edge. The last item is always the live view.
/// Selection is shown only by opacity: the active item is at full strength, the rest are dimmed.
struct FilmStrip: View {
    @EnvironmentObject var model: AppModel

    static let height: CGFloat = 88
    static let tileWidth: CGFloat = height * 4 / 3

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(model.session.shots) { shot in
                        ShotTile(shot: shot, active: model.session.selectedID == shot.id)
                            .id(shot.id)
                            .onTapGesture { select(shot.id) }
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                    LiveTile(image: model.liveThumb, active: model.session.selectedID == nil)
                        .id("live")
                        .onTapGesture { select(nil) }
                }
                .animation(.smooth(duration: 0.25), value: model.session.shots.map(\.id))
            }
            .onChange(of: model.session.shots.count) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo("live", anchor: .trailing) }
            }
            .onChange(of: model.session.selectedID) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(model.session.selectedID ?? "live") }
            }
        }
        .frame(height: Self.height)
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
            .frame(width: FilmStrip.tileWidth, height: FilmStrip.height)
            .clipped()
            .opacity(active ? 1 : 0.45)
            .contentShape(Rectangle())
            .animation(.smooth(duration: 0.25), value: active)
    }
}

struct ShotTile: View {
    let shot: SessionStore.Shot
    let active: Bool

    var body: some View {
        Tile(active: active) {
            ZStack {
                Color.white.opacity(0.04)
                if let thumb = shot.thumb {
                    Image(decorative: thumb, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ProgressView().controlSize(.small)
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
        .help(shot.displayName)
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
