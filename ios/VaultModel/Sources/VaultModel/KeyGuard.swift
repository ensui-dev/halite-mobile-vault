import Foundation

/// Whether the device can protect the vault key with the person's authentication.
public enum Availability: Sendable { case ready, noPasscode, unavailable }

/// Why the key couldn't be used.
public enum KeyGuardError: Error, LocalizedError, Equatable {
    /// There's no key: the passcode was removed, which deletes it (DM29), or the vault was made
    /// on another phone.
    case noKey
    /// The person dismissed the system prompt.
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .noKey:
            "This iPhone's passcode was removed, so the key that opens your accounts was deleted. Set a passcode, then restore them from your backup file."
        case .cancelled: "Cancelled."
        }
    }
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
