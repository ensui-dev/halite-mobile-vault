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

/// AutoFill's sheet, with no matching account (vault.md §9a): every account, those whose service
/// name appears in the page's domain first (a hint, never a match).
public func autoFillChoices(_ accounts: [AccountInfo], host: String) -> [AccountInfo] {
    let domain = host.lowercased()
    func named(_ a: AccountInfo) -> Bool {
        let service = a.issuer.lowercased().filter { !$0.isWhitespace }
        return !service.isEmpty && domain.contains(service)
    }
    return accounts.filter(named) + accounts.filter { !named($0) }
}

/// The page's domain as the system passes it (vault.md §9a: shown exactly so, never converted):
/// a URL's host, or the domain itself.
public func autoFillHost(identifier: String, isURL: Bool) -> String {
    guard isURL else { return identifier }
    // Cut by hand: URLComponents turns an xn-- host into Unicode, which §9a forbids here.
    var rest = Substring(identifier)
    if let scheme = rest.range(of: "://") { rest = rest[scheme.upperBound...] }
    rest = rest.prefix { !"/?#".contains($0) }
    if let at = rest.lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
    if let colon = rest.lastIndex(of: ":"), !rest.hasPrefix("[") { rest = rest[..<colon] }
    return rest.isEmpty ? identifier : String(rest)
}

/// Flags the app and its AutoFill extension share (the App Group's defaults).
public protocol SharedFlags: AnyObject {
    /// Face ID or Touch ID changed (DM29) and Accounts hasn't shown its banner yet: the extension
    /// can't show it, so it's kept until the app has (vault.md §2, §9a).
    var biometryWarningPending: Bool { get set }
}

public final class MemoryFlags: SharedFlags {
    public var biometryWarningPending = false
    public init() {}
}

public final class GroupFlags: SharedFlags {
    private let defaults = UserDefaults(suiteName: VaultFolder.appGroup) ?? .standard
    public init() {}
    public var biometryWarningPending: Bool {
        get { defaults.bool(forKey: "biometry-warning-pending") }
        set { defaults.set(newValue, forKey: "biometry-warning-pending") }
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
