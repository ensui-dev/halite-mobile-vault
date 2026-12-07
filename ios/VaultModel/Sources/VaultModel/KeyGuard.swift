import Foundation

/// Whether the device can protect the vault key with the person's authentication.
public enum Availability: Sendable { case ready, noPasscode, unavailable }

/// Why the key couldn't be used.
public enum KeyGuardError: Error, LocalizedError, Equatable {
    /// Face ID or Touch ID changed, or the passcode was removed: the key is gone for good (D30).
    case invalidated
    /// There's no key (the vault was made on another phone, or the key was deleted).
    case noKey
    /// The person dismissed the system prompt.
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidated, .noKey:
            "Face ID or Touch ID changed on this iPhone, or its passcode was removed, so the key that opens your accounts stopped working. Restore them from your backup file."
        case .cancelled: "Cancelled."
        }
    }
}

/// The key that wraps the vault's data key (vault.md §1; suite D29–D30). Wrapping needs no
/// authentication; unwrapping asks for Face ID, Touch ID or the passcode every time, through the
/// system's own prompt with `reason`. On iPhone it's a Secure Enclave key, invalidated when the
/// enrolled faces or fingers change (`SecureEnclaveKeyGuard` in the app).
public protocol KeyGuard: AnyObject, Sendable {
    func availability() -> Availability
    func keyExists() -> Bool
    func createKey() throws
    func deleteKey()
    func wrap(_ dataKey: Data) throws -> Data
    /// Blocks while the system prompt is up: call it off the main thread.
    func unwrap(_ wrapped: Data, reason: String) throws -> Data
}
