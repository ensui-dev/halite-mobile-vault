import HaliteUI
import SwiftUI
import XCTest
@testable import VaultModel

/// Swipe actions are labelled in white by iOS: the fill must read with white in every mode.
final class SwipeTintTests: XCTestCase {
    /// WCAG 2 contrast of two opaque colours (Color.Resolved's components are linear sRGB).
    private func contrast(_ a: Color, _ b: Color) -> Double {
        func lum(_ c: Color) -> Double {
            let r = c.resolve(in: EnvironmentValues())
            return 0.2126 * Double(r.red) + 0.7152 * Double(r.green) + 0.0722 * Double(r.blue)
        }
        let (x, y) = (lum(a), lum(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testWhiteReadsOnEverySwipeFillInEveryMode() {
        for mode in HaliteMode.allCases {
            let dark = mode == HaliteMode(dark: true, highContrast: false) || mode == HaliteMode(dark: true, highContrast: true)
            let colors = HaliteColors.of(.vault, mode)
            XCTAssertGreaterThanOrEqual(contrast(.white, SwipeTint.primary.color(colors, dark: dark)), 4.5, "\(mode)")
        }
    }

    func testTheOldFillFailedInDark() {
        XCTAssertLessThan(contrast(.white, HaliteColors.of(.vault, HaliteMode(dark: true, highContrast: false)).actionPrimary), 2)
    }
}
