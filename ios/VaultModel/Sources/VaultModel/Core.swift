import Foundation
import HaliteCore

/// What the app needs from the Rust core, behind small protocols so the app's logic is tested
/// without the native library (the same shape as the Android app's Store and OpenVault).
/// `CoreStore` and `CoreVault` are the real ones.
public protocol Store: AnyObject {
    func exists() -> Bool
    func wrappedKey() throws -> Data
    func newDataKey() throws -> Data
    func create(dataKey: Data, wrappedKey: Data) throws -> OpenVault
    func open(dataKey: Data) throws -> OpenVault
    /// Reads a backup (slow: Argon2id) and returns its account count, kept for `createRestored`.
    func readBackup(file: Data, passphrase: Data) throws -> Int
    func createRestored(dataKey: Data, wrappedKey: Data) throws -> OpenVault
    /// Adds the read backup's accounts that `into` doesn't have yet (DM13).
    func mergeRestored(into: OpenVault) throws -> Merged
    /// Check backup file (§7a): compares the read backup with `against` by setup key, changing
    /// nothing, and forgets the backup.
    func checkRestored(against: OpenVault) throws -> BackupCheck
    func delete() throws
}

/// An unlocked vault.
public protocol OpenVault: AnyObject {
    func accounts(query: String) throws -> [AccountInfo]
    /// AutoFill's matches for a page at `host`: accounts whose website is it or a parent of it.
    func accountsForHost(_ host: String) throws -> [AccountInfo]
    func codes(unixTime: UInt64) throws -> [CodeInfo]
    func addLink(_ link: Data) throws -> UInt64
    /// A camera frame's brightness plane: a setup code found and added, another QR code, or none.
    func scanFrame(luma: Data, width: Int, height: Int, rowStride: Int) throws -> ScanResult
    func edit(id: UInt64, issuer: String, account: String) throws
    /// The optional Website (DM26); "" clears it. The core checks and shortens it.
    func setWebsite(id: UInt64, website: String) throws
    func remove(id: UInt64) throws
    func backupNeed() throws -> BackupNeed
    func backup(passphrase: Data) throws -> Data
    func backupDone() throws
    /// Re-reads the vault if another process (the AutoFill extension) saved it since; true if
    /// anything changed. Throws if it was deleted or replaced meanwhile.
    func reloadIfChanged() throws -> Bool
    func lock()
}

/// What restoring from Settings did.
public struct Merged: Equatable, Sendable {
    public let added: Int
    public let alreadyHere: Int

    public init(added: Int, alreadyHere: Int) {
        self.added = added
        self.alreadyHere = alreadyHere
    }

    /// "Added 2 accounts. 1 was already here."
    public var sentence: String {
        func accounts(_ n: Int) -> String { n == 1 ? "1 account" : "\(n) accounts" }
        switch (added, alreadyHere) {
        case (0, 0): return "This backup has no accounts."
        case (0, 1): return "That account was already here."
        case (0, _): return "All \(accounts(alreadyHere)) were already here."
        case (_, 0): return "Added \(accounts(added))."
        default: return "Added \(accounts(added)). \(alreadyHere) \(alreadyHere == 1 ? "was" : "were") already here."
        }
    }
}

public final class CoreStore: Store {
    private let store: VaultStore
    private let dir: URL
    private var restored: BackupContents?

    public init(dir: String) {
        self.dir = URL(fileURLWithPath: dir, isDirectory: true)
        store = VaultStore(dir: dir)
        // A vault made before the folder was excluded gets excluded now; a new one is checked
        // again, throwing, when it's created.
        try? VaultFolder.prepare(self.dir)
    }

    public func exists() -> Bool { store.exists() }
    public func wrappedKey() throws -> Data { try store.wrappedKey() }
    public func newDataKey() throws -> Data { try HaliteCore.newDataKey() }
    public func create(dataKey: Data, wrappedKey: Data) throws -> OpenVault {
        try VaultFolder.prepare(dir)
        return CoreVault(try store.create(dataKey: dataKey, wrappedKey: wrappedKey))
    }
    public func open(dataKey: Data) throws -> OpenVault { CoreVault(try store.open(dataKey: dataKey)) }

    public func readBackup(file: Data, passphrase: Data) throws -> Int {
        let contents = try openBackup(file: file, passphrase: passphrase)
        restored = contents
        return Int(contents.count())
    }

    public func createRestored(dataKey: Data, wrappedKey: Data) throws -> OpenVault {
        guard let contents = restored else { throw ModelError.message("No backup was read.") }
        try VaultFolder.prepare(dir)
        restored = nil
        return CoreVault(try store.createRestored(dataKey: dataKey, wrappedKey: wrappedKey, backup: contents))
    }

    public func mergeRestored(into: OpenVault) throws -> Merged {
        guard let contents = restored, let v = into as? CoreVault else { throw ModelError.message("No backup was read.") }
        // The core keeps the backup if the merge fails, so it can be retried.
        let r = try v.vault.mergeBackup(backup: contents)
        restored = nil
        return Merged(added: Int(r.added), alreadyHere: Int(r.alreadyHere))
    }

    public func checkRestored(against: OpenVault) throws -> BackupCheck {
        guard let contents = restored, let v = against as? CoreVault else { throw ModelError.message("No backup was read.") }
        defer { restored = nil }
        return try v.vault.checkBackup(backup: contents)
    }

    public func delete() throws { try store.delete() }
}

final class CoreVault: OpenVault {
    let vault: Vault
    init(_ vault: Vault) { self.vault = vault }

    func accounts(query: String) throws -> [AccountInfo] { try vault.accounts(query: query) }
    func accountsForHost(_ host: String) throws -> [AccountInfo] { try vault.accountsForHost(host: host) }
    func codes(unixTime: UInt64) throws -> [CodeInfo] { try vault.codes(unixTime: unixTime) }
    func addLink(_ link: Data) throws -> UInt64 { try vault.addLink(link: link) }
    func scanFrame(luma: Data, width: Int, height: Int, rowStride: Int) throws -> ScanResult {
        try vault.scanFrame(luma: luma, width: UInt32(width), height: UInt32(height), rowStride: UInt32(rowStride))
    }
    func edit(id: UInt64, issuer: String, account: String) throws { try vault.edit(id: id, issuer: issuer, account: account) }
    func setWebsite(id: UInt64, website: String) throws { try vault.setWebsite(id: id, website: website) }
    func remove(id: UInt64) throws { try vault.remove(id: id) }
    func backupNeed() throws -> BackupNeed { try vault.backupNeed() }
    func backup(passphrase: Data) throws -> Data { try vault.backup(passphrase: passphrase) }
    func backupDone() throws { try vault.backupDone() }
    func reloadIfChanged() throws -> Bool { try vault.reloadIfChanged() }
    func lock() { vault.lock() }
}

/// The vault's folder stays out of iCloud and computer (Finder) backups (vault.md §9): the
/// encrypted backup file is the only copy, as on Android. Apple doesn't say whether
/// device-to-device transfer honours the flag, but the key is this-device-only, so a transferred
/// vault couldn't be opened anyway.
public enum VaultFolder {
    /// The App Group that holds the vault's folder (vault.md §9a: the AutoFill extension reads it).
    public static let appGroup = "group.sh.halite.vault"

    /// Where the vault lives: in the App Group's container when the app has it, otherwise (no
    /// entitlement, e.g. an unsigned build) where it always was. A folder left at the old place
    /// is moved over first (`move`).
    public static func location(files: FileManager = .default) -> URL {
        let old = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vault", isDirectory: true)
        guard let group = files.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return old }
        let new = group.appendingPathComponent("Library/Application Support/vault", isDirectory: true)
        return resolve(old: old, new: new, files: files)
    }

    /// Moves `old` to `new` if it can, then says where the vault is: the old folder while it's
    /// still there and the new one is missing or empty (the move failed), so a vault is never
    /// left unseen behind an empty new folder, where Get started would make a second one.
    static func resolve(old: URL, new: URL, files: FileManager = .default) -> URL {
        move(from: old, to: new, files: files)
        let newEmpty = !files.fileExists(atPath: new.path) || ((try? files.contentsOfDirectory(atPath: new.path).isEmpty) ?? true)
        return files.fileExists(atPath: old.path) && newEmpty ? old : new
    }

    /// Moves a vault folder from `old` to `new`, once: when `new` is missing (a rename, same volume)
    /// or empty (its files moved one by one). A non-empty `new` is never touched, and `old` is
    /// then left as it is. Failures leave the old folder in place; the next launch tries again.
    public static func move(from old: URL, to new: URL, files: FileManager = .default) {
        guard files.fileExists(atPath: old.path) else { return }
        do {
            if !files.fileExists(atPath: new.path) {
                try files.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
                try files.moveItem(at: old, to: new)
            } else if try files.contentsOfDirectory(atPath: new.path).isEmpty {
                for name in try files.contentsOfDirectory(atPath: old.path) {
                    try files.moveItem(at: old.appendingPathComponent(name), to: new.appendingPathComponent(name))
                }
                try files.removeItem(at: old)
            }
        } catch {
            // Left where it was: `resolve` keeps using the old folder, and the next launch tries again.
        }
    }

    /// Creates the folder if needed, owner-only (0700, as the core makes it), and excludes it
    /// (and so everything in it) from backups. An existing folder is made owner-only too.
    public static func prepare(_ dir: URL) throws {
        let files = FileManager.default
        let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        if files.fileExists(atPath: dir.path) {
            try files.setAttributes(ownerOnly, ofItemAtPath: dir.path)
        } else {
            try files.createDirectory(at: dir, withIntermediateDirectories: true, attributes: ownerOnly)
        }
        var url = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}

/// An error whose text is shown as is.
public enum ModelError: Error, LocalizedError, Equatable {
    case message(String)
    /// The vault locked under an action. Never shown (vault.md §1: never a "Halite Vault is
    /// locked." message): the lock screen is already up, and the action is simply dropped.
    case locked
    public var errorDescription: String? {
        switch self {
        case .message(let m): m
        case .locked: nil
        }
    }
}
