import SwiftUI

enum Theme {
    static let image = Color.black
    static let chrome = Color(red: 0x1F / 255, green: 0x1E / 255, blue: 0x1D / 255)
    static let chromeLine = Color.white.opacity(0.08)
    static let text = Color(red: 0xEC / 255, green: 0xE9 / 255, blue: 0xE2 / 255)
    static let textSecondary = Color(red: 0x9C / 255, green: 0x9A / 255, blue: 0x92 / 255)
    static let accent = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
    static let live = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
    static let ok = Color(red: 0x32 / 255, green: 0xD7 / 255, blue: 0x4B / 255)
    static let busy = Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)
}

extension View {
    /// Liquid Glass on macOS 26, a thin material before that.
    @ViewBuilder
    func glass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 0.5))
        }
    }
}
