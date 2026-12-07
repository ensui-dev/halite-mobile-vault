import HaliteUI
import SwiftUI

extension HaliteIcon {
    /// The icon as a template image, for the places that draw only images (swipe actions draw
    /// an Image and a Text, and nothing else): rendered once at the given size, then tinted like
    /// a symbol.
    @MainActor
    func image(size: CGFloat = 24) -> Image {
        let renderer = ImageRenderer(content: HaliteIconView(self, size: size).foregroundStyle(.black))
        renderer.scale = 3
        guard let ui = renderer.uiImage else { return Image(systemName: "questionmark") }
        return Image(uiImage: ui.withRenderingMode(.alwaysTemplate))
    }
}
