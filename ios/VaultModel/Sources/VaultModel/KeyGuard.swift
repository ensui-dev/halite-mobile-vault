import Foundation
import LocalAuthentication
import Security
import os

/// Whether the device can protect the vault key with the person's authentication.
public enum Availability: Sendable { case ready, noPasscode, unavailable }

/// Why the key couldn't be used.
public enum KeyGuardError: Error, LocalizedError, Equatable {
    /// There's no key: the passcode was removed, which deletes it (DM29), or the vault was made
    /// on another phone.
    case noKey
    /// The person dismissed the system prompt.
    case cancelled
    /// The prompt was asked for while the app couldn't show it yet (LAError.notInteractive): not
    /// the person's doing, so nothing to show; the automatic prompt tries again.
    case notInteractive
    /// Anything else the system's authentication or the Secure Enclave refused with: the screen
    /// says so in its own words, never the system's error text.
    case unlockFailed

    public var errorDescription: String? {
        switch self {
        case .noKey:
            "This iPhone's passcode was removed, so the key that opens your accounts was deleted. Set a passcode, then restore them from your backup file."
        case .cancelled: "Cancelled."
        case .notInteractive: "Cancelled."
        case .unlockFailed: UnlockFailure.text
        }
    }
}

/// The Locked screen's words when unlocking fails unexpectedly.
public enum UnlockFailure {
    /// vault.md §2 (ux/mobile ec49afc): no cause, no code; the details go only to the debug log.
    public static let text = "Halite Vault couldn't unlock. Try again, and if it keeps failing, restart your iPhone."
}

/// A failure from the system's authentication or the key's decryption, as KeyGuardError: the
/// person's cancels (and the system's or the app's) as `.cancelled`, a prompt asked for too early as
/// `.notInteractive`, a missing key as `.noKey`, and anything else as `.unlockFailed`.
public func keyGuardError(from error: Error) -> KeyGuardError {
    if let known = error as? KeyGuardError { return known }
    let e = error as NSError
    // vault.md §2: the system's details go to the local debug log only, never to the screen.
    Logger(subsystem: "sh.halite.vault", category: "unlock").debug("unlock failed: \(e.domain, privacy: .public) \(e.code, privacy: .public)")
    if e.domain == LAErrorDomain {
        switch e.code {
        case LAError.userCancel.rawValue, LAError.systemCancel.rawValue, LAError.appCancel.rawValue: return .cancelled
        case LAError.notInteractive.rawValue: return .notInteractive
        default: return .unlockFailed
        }
    }
    if e.domain == NSOSStatusErrorDomain {
        switch e.code {
        case Int(errSecUserCanceled): return .cancelled
        case Int(errSecItemNotFound): return .noKey
        default: return .unlockFailed
        }
    }
    return .unlockFailed
}

/// The data key, and whether the enrolled faces or fingers changed since the last unlock.
public struct Unwrapped: Sendable {
    public var dataKey: Data
    public var biometryChanged: Bool

    public init(dataKey: Data, biometryChanged: Bool) {
        self.dataKey = dataKey
        self.biometryChanged = biometryChanged
    }
}

/// Whether the enrolled faces or fingers changed (DM29), from the biometry state recorded at the
/// last unlock (or when the key was made) and the one now; nil = none enrolled. A change no
/// longer loses the key (only removing the passcode does); it makes that unlock ask for the
/// passcode and shows a warning once. The owner's rule:
/// - nothing enrolled now: not a change (removing Face ID or Touch ID entirely lets no one new in),
///   and the recorded state is kept, never replaced with nil;
/// - enrolled now but not before: biometrics were added, a change;
/// - both enrolled and different: a change.
public func biometryChanged(recorded: Data?, current: Data?) -> Bool {
    guard let current else { return false }
    return recorded != current
}

/// The key that wraps the vault's data key (vault.md §1–2; suite D29, DM29). Wrapping needs no
/// authentication; unwrapping asks for Face ID, Touch ID or the passcode every time, through the
/// system's own prompt with `reason`, and only the passcode after the faces or fingers changed.
/// On iPhone it's a Secure Enclave key, deleted when the passcode is removed
/// (`SecureEnclaveKeyGuard` in the app).
public protocol KeyGuard: AnyObject, Sendable {
    func availability() -> Availability
    func keyExists() -> Bool
    func createKey() throws
    func deleteKey()
    func wrap(_ dataKey: Data) throws -> Data
    /// Blocks while the system prompt is up: call it off the main thread.
    func unwrap(_ wrapped: Data, reason: String) throws -> Unwrapped
}
