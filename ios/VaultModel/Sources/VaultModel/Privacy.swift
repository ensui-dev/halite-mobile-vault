import Foundation

/// How a code shows when it mustn't be seen (pattern 10): while the screen is recorded or
/// mirrored, and (later) with Hide codes on.
public enum Masked {
    /// "123 456" → "••• •••": the grouping stays, every digit becomes a dot.
    public static func code(_ display: String) -> String {
        String(display.map { $0.isNumber ? "•" : $0 })
    }
}

/// With Hide codes on, [Show] shows one code for 10 seconds (vault.md §3); showing another hides
/// the first.
public struct Reveal: Equatable, Sendable {
    public static let seconds: TimeInterval = 10
    public private(set) var id: UInt64?
    public private(set) var until: Date?

    public init() {}

    public mutating func show(_ id: UInt64, at now: Date) {
        self.id = id
        until = now.addingTimeInterval(Self.seconds)
    }

    public func isShown(_ id: UInt64, at now: Date) -> Bool {
        self.id == id && (until.map { now < $0 } ?? false)
    }

    public mutating func hide() { self = Reveal() }
}
