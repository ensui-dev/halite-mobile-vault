import Foundation
import HaliteCore

/// When the scanner says "That QR code isn't a two-factor setup code." (vault.md §4): after
/// `showAfter` on a QR code that isn't one. The count restarts if that code is out of the frame
/// for more than `gap`; once shown, the sentence goes when no such code has been seen for
/// `hideAfter`, or when a setup code is found. The same rule as Android's ScanNotice.
public struct ScanNotice: Sendable {
    public static let showAfter: TimeInterval = 5
    public static let gap: TimeInterval = 1
    public static let hideAfter: TimeInterval = 2
    public static let sentence = "That QR code isn't a two-factor setup code."

    private var since: Date?
    private var lastSeen: Date?
    private var shown = false

    public init() {}

    /// One frame's result at `now`; returns whether the sentence shows.
    public mutating func frame(_ scan: ScanResult, at now: Date) -> Bool {
        let last = lastSeen
        if scan == .notASetupCode {
            if since == nil || last.map({ now.timeIntervalSince($0) > Self.gap }) ?? true { since = now }
            lastSeen = now
            if now.timeIntervalSince(since ?? now) >= Self.showAfter { shown = true }
        } else {
            if case .added = scan { shown = false }
            if last.map({ now.timeIntervalSince($0) > Self.gap }) ?? true { since = nil }
            if shown && (last.map { now.timeIntervalSince($0) >= Self.hideAfter } ?? true) { shown = false }
        }
        return shown
    }
}

/// Reads camera frames off the main thread: the open vault's scanFrame finds a QR code and, when
/// it's a setup code, adds the account. Made by `AppModel.frameScanner()`; the model is told about
/// an added account with `AppModel.scanned(_:)`.
public final class FrameScanner: @unchecked Sendable {
    private let vault: OpenVault

    init(_ vault: OpenVault) { self.vault = vault }

    /// One frame's brightness plane (8-bit luma, `rowStride` bytes a row).
    public func scan(luma: Data, width: Int, height: Int, rowStride: Int) throws -> ScanResult {
        try vault.scanFrame(luma: luma, width: width, height: height, rowStride: rowStride)
    }
}
