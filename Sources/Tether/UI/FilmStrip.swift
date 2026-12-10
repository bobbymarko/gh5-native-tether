import SwiftUI

/// Session photos along the bottom. The last item is always LIVE.
struct FilmStrip: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.session.shots) { shot in
                        ShotTile(shot: shot, selected: model.session.selectedID == shot.id)
                            .id(shot.id)
                            .onTapGesture { select(shot.id) }
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                    LiveTile(image: model.liveThumb, selected: model.session.selectedID == nil)
                        .id("live")
                        .onTapGesture { select(nil) }
                }
                .padding(.horizontal, 14)
                .frame(maxHeight: .infinity)
                .animation(.smooth(duration: 0.25), value: model.session.shots.map(\.id))
            }
            .onChange(of: model.session.shots.count) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo("live", anchor: .trailing) }
            }
            .onChange(of: model.session.selectedID) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(model.session.selectedID ?? "live") }
            }
        }
        .frame(height: 88)
        .background(Theme.chrome)
        .overlay(alignment: .top) { Rectangle().fill(Theme.chromeLine).frame(height: 1) }
    }

    private func select(_ id: String?) {
        withAnimation(.smooth(duration: 0.25)) { model.session.selectedID = id }
    }
}

private struct TileFrame<Content: View>: View {
    let selected: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: 72, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.06), lineWidth: selected ? 2 : 1)
            )
            .contentShape(Rectangle())
    }
}

struct ShotTile: View {
    let shot: SessionStore.Shot
    let selected: Bool

    var body: some View {
        TileFrame(selected: selected) {
            ZStack {
                Color.white.opacity(0.05)
                if let thumb = shot.thumb {
                    Image(decorative: thumb, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .help(shot.displayName)
    }
}

struct LiveTile: View {
    let image: CGImage?
    let selected: Bool

    var body: some View {
        TileFrame(selected: selected) {
            ZStack {
                Color.black
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .opacity(0.55)
                }
                HStack(spacing: 4) {
                    Circle().fill(Theme.live).frame(width: 6, height: 6)
                    Text("LIVE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.white)
                }
            }
        }
        .help("Back to live view (Esc)")
    }
}
