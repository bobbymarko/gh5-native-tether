import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    private var reviewing: Bool { model.session.selectedID != nil }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Theme.image

                ZoomCanvas(handle: model.liveCanvas) { model.zoomChanged($0, fromLive: true) }
                    .opacity(reviewing ? 0 : 1)
                ZoomCanvas(handle: model.reviewCanvas) { model.zoomChanged($0, fromLive: false) }
                    .opacity(reviewing ? 1 : 0)
                    .allowsHitTesting(reviewing)

                if model.showGrid { GridOverlay().allowsHitTesting(false) }

                if !model.camera.isLive && !reviewing { EmptyState() }

                Color.black
                    .opacity(model.flash ? 0.55 : 0)
                    .allowsHitTesting(false)

                VStack(spacing: 8) {
                    StatusPill()
                    if let toast = model.toast {
                        Toast(message: toast).transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer()
                    ShootingControls()
                }
                .padding(.top, 14)
            }
            .clipped()

            FilmStrip()
        }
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
        .padding(.bottom, 120)
    }

    private var title: String {
        if case .connecting(let name) = model.camera.state { return "Connecting to \(name)…" }
        return "Connect your LUMIX"
    }
}
