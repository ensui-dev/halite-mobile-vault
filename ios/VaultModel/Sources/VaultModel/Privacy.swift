import Foundation

/// How a code shows when it mustn't be seen (pattern 10): while the screen is recorded or
/// mirrored, and (later) with Hide codes on.
public enum Masked {
    /// "123 456" → "••• •••": the grouping stays, every digit becomes a dot.
    public static func code(_ display: String) -> String {
        String(display.map { $0.isNumber ? "•" : $0 })
    }
}
