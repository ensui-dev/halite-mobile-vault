import HaliteUI
import SwiftUI

/// The fill behind a row's swipe action. iOS always labels swipe actions in white, so the fill
/// is the dark one of the action pair in every mode (pattern 1, swipe rule): actionPrimary in
/// light, actionPrimarySubtle in dark, where actionPrimary is light and fails with white.
/// Core 0.3.0's `.haliteSwipeTint` replaces this. Vault has no destructive swipe (vault.md §3),
/// and light `danger` reads only 3.3:1 with white, so there's no danger case here.
public enum SwipeTint {
    case primary

    public func color(_ colors: HaliteColors, dark: Bool) -> Color {
        dark ? colors.actionPrimarySubtle : colors.actionPrimary
    }
}
