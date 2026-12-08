import HaliteUI
import SwiftUI

/// An error line (vault.md §1, pattern 4): `danger` with the error glyph, never colour alone. The
/// glyph is decorative for screen readers; the sentence says it all.
struct StatusLine: View {
    let text: String
    var font: Font = HaliteType.body
    var alignment: TextAlignment = .leading
    @Environment(\.haliteColors) private var colors

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HaliteIconView(.xDiamondFill, size: font == HaliteType.detail || font == .footnote ? 16 : 20).accessibilityHidden(true)
            Text(text).font(font).multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(colors.danger)
    }
}
