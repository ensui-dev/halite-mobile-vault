import Foundation
import HaliteCore

/// What iOS keeps for AutoFill's QuickType suggestions (vault.md §9a), outside the encrypted vault:
/// only accounts that have a Website, and only that website and the service name, never the
/// account name or email.
public struct AutoFillEntry: Hashable, Sendable {
    /// The account's id, for the extension to find it again.
    public let id: UInt64
    /// The bare ASCII domain (`github.com`), as AutoFill matches it.
    public let website: String
    /// "GitHub"; an account without a service name shows its website instead.
    public let service: String

    public init(id: UInt64, website: String, service: String) {
        self.id = id
        self.website = website
        self.service = service
    }

    public static func entries(_ accounts: [AccountInfo]) -> [AutoFillEntry] {
        accounts.filter { !$0.website.isEmpty }.map {
            AutoFillEntry(id: $0.id, website: $0.website, service: $0.issuer.isEmpty ? $0.website : $0.issuer)
        }
    }
}

/// The system's list of credential identities (ASCredentialIdentityStore in the app).
public protocol AutoFillIdentities: Sendable {
    /// Replaces the whole list. Does nothing while AutoFill is off for Halite Vault (iOS clears
    /// the list itself when it's turned off).
    func replace(with entries: [AutoFillEntry]) async
    func removeAll() async
}

/// No AutoFill (tests, and wherever the system's list isn't wanted).
public struct NoAutoFill: AutoFillIdentities {
    public init() {}
    public func replace(with entries: [AutoFillEntry]) async {}
    public func removeAll() async {}
}
