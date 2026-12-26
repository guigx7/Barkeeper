import AppKit
import SwiftUI

extension Optional where Wrapped == NSAppearance {
    /// Dark when unknown: the menu bar over most wallpapers.
    var isDark: Bool { self?.bestMatch(from: [.aqua, .darkAqua]) != .aqua }
}

extension View {
    /// Background of Barkeeper's floating panels: Liquid Glass on macOS 26, a blurred material before.
    @ViewBuilder
    func panelBackground<S: InsettableShape>(_ shape: S) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
                .clipShape(shape)
        }
    }
}
