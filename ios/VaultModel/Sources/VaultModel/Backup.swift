import Foundation
import HaliteCore

/// The Back up screen's rules (vault.md §6), without UI, the same as on Android.
public enum Backup {
    /// The shortest backup passphrase.
    public static let minPassphrase = 12

    /// "halite-backup-2026-12-02.halb", in the phone's own calendar day.
    public static func fileName(on date: Date, calendar: Calendar = .current) -> String {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "halite-backup-%04d-%02d-%02d.halb", d.year ?? 0, d.month ?? 0, d.day ?? 0)
    }

    /// After restoring on a phone with no accounts (first run or key lost): "Restored 3 accounts."
    public static func restoredSentence(_ accounts: Int) -> String {
        accounts == 1 ? "Restored 1 account." : "Restored \(accounts) accounts."
    }

    /// Dates sit inside English sentences, so they're formatted in the app's language (English)
    /// with the phone's region for the order (components.md): a Japanese phone gets
    /// "December 7, 2026", not "2026年12月7日".
    public static func textLocale(_ phone: Locale = .current) -> Locale {
        Locale(languageCode: .english, languageRegion: phone.region)
    }

    /// "halite-backup-2026-12-01.halb · 1 December 2026": the chosen file, by name and date.
    public static func fileLine(name: String, date: Date?, locale: Locale = textLocale()) -> String {
        guard let date else { return name }
        return "\(name) · \(dayLine(date, locale: locale))"
    }

    /// "1 December 2026" in the UK, "December 1, 2026" in the US.
    public static func dayLine(_ date: Date, locale: Locale = textLocale()) -> String {
        date.formatted(Date.FormatStyle(locale: locale).day().month(.wide).year())
    }

    /// The Accounts banner while changes aren't in the backup: "2 accounts aren't in your backup
    /// yet.", or, after renames or deletions only, "Recent changes aren't in your backup yet."
    /// The first backup's way out (DM12, §6) with several accounts, its dialog naming up to three
    /// services: "GitHub, Proton and Mastodon", or "GitHub, Proton, Mastodon and 2 more".
    public static func deleteInstead(titles: [String]) -> (label: String, alert: ConfirmationCopy) {
        let n = titles.count
        let named = titles.count > 3 ? titles.prefix(3) + ["\(n - 3) more"] : titles[...]
        let list = named.count > 1 ? named.dropLast().joined(separator: ", ") + " and " + named.last! : named.joined()
        return ("Delete these \(n) accounts instead",
                ConfirmationCopy(title: "Delete these \(n) accounts?",
                                 message: "\(list). You'll need each service's setup link or QR code again to add them back.",
                                 button: "Delete \(n) accounts"))
    }

    public static func staleSentence(notBackedUp: Int) -> String {
        switch notBackedUp {
        case 0: "Recent changes aren't in your backup yet."
        case 1: "1 account isn't in your backup yet."
        default: "\(notBackedUp) accounts aren't in your backup yet."
        }
    }
}

/// Where Share… puts its temporary copy of the backup. The copy is deleted when the share sheet
/// closes; if the app is killed with the sheet open, the next launch or the next Back up sweeps
/// it (encrypted, but it shouldn't linger).
public enum ShareFolder {
    public static func url(in tmp: URL = FileManager.default.temporaryDirectory) -> URL {
        tmp.appendingPathComponent("share", isDirectory: true)
    }

    /// The share copy for `name`, in a fresh folder.
    public static func file(named name: String, in tmp: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let dir = url(in: tmp)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent(name)
    }

    /// Deletes every leftover share copy.
    public static func sweep(in tmp: URL = FileManager.default.temporaryDirectory) {
        try? FileManager.default.removeItem(at: url(in: tmp))
    }
}

/// An account as confirmations name it: "GitHub (you@example.net)", or the name alone when
/// there's no service.
public func confirmationName(title: String, account: String, hasService: Bool) -> String {
    hasService ? "\(title) (\(account))" : title
}

/// A confirmation's alert: its title, message and the danger button.
public struct ConfirmationCopy: Equatable, Sendable {
    public let title: String
    public let message: String
    public let button: String

    public init(title: String, message: String, button: String) {
        self.title = title
        self.message = message
        self.button = button
    }
}

/// Deleting every account (DM14, vault.md §8).
public enum DeleteAll {
    /// `count` nil: the vault can't be opened (key lost). `only`: the one account's name, as
    /// `confirmationName` gives it, when there's exactly one.
    public static func copy(count: Int?, only: String?) -> ConfirmationCopy {
        let confirm = " Type “delete” to confirm."
        if count == 1, let only {
            return ConfirmationCopy(title: "Delete \(only) from this iPhone?",
                                    message: "Only a backup file can bring it back." + confirm,
                                    button: "Delete account")
        }
        let title = switch count {
        case let n? where n > 1: "Delete all \(n) accounts from this iPhone?"
        default: "Delete all accounts from this iPhone?"
        }
        return ConfirmationCopy(title: title, message: "Only a backup file can bring them back." + confirm,
                                button: "Delete all accounts")
    }

    /// The person typed "delete" (any case, spaces around ignored).
    public static func confirmed(_ typed: String) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "delete"
    }
}

/// The passphrase, its repeat and the acknowledgement.
public struct BackupForm: Equatable, Sendable {
    /// Changing either passphrase unticks the acknowledgement: it was for a different passphrase.
    public var passphrase = "" { didSet { if passphrase != oldValue { acknowledged = false } } }
    public var again = "" { didSet { if again != oldValue { acknowledged = false } } }
    /// "Halite Vault can't recover this passphrase. Keep it somewhere safe." [I've saved it]
    public var acknowledged = false

    public init() {}

    /// The live count while the passphrase is too short: "8 of 12 characters".
    public var count: String? {
        let n = passphrase.count
        return n == 0 || n >= Backup.minPassphrase ? nil : "\(n) of \(Backup.minPassphrase) characters"
    }

    /// Said under the second field as soon as it's complete (as long as the first) and differs.
    public var mismatch: Bool { !again.isEmpty && again.count >= passphrase.count && again != passphrase }

    /// Save to a file and Share… turn on: long enough, the same twice, acknowledged.
    public var ready: Bool { passphrase.count >= Backup.minPassphrase && passphrase == again && acknowledged }

    /// Forgets the passphrase once the backup has left.
    public mutating func clear() { self = BackupForm() }
}

/// How the backup left the app; the screen says so before [Done].
public enum BackupOutcome: Equatable, Sendable {
    case saved(name: String, accounts: Int)
    case shared

    public var title: String {
        switch self {
        case .saved: "Backup saved"
        case .shared: "Backup handed to Share"
        }
    }

    public var detail: String {
        switch self {
        case let .saved(name, accounts): "\(name), \(accounts == 1 ? "1 account" : "\(accounts) accounts")."
        case .shared: "Check it arrived where you sent it: Halite Vault can't tell."
        }
    }
}

/// §6 (ux/mobile 33fdc21): what a failed save says, never the system's text. Two named reasons, only
/// when the system reports exactly that (no space; no permission to write there); anything else gets
/// the default line. nil: the person cancelled the save panel or the share sheet, so nothing shows.
public func backupFailure(_ error: Error) -> String? {
    let e = error as NSError
    if e.domain == NSCocoaErrorDomain && e.code == NSUserCancelledError { return nil }
    if isOutOfSpace(e) || (e.userInfo[NSUnderlyingErrorKey] as? NSError).map(isOutOfSpace) == true {
        return "Couldn't save the backup: there isn't enough space there. Free some space, or choose another place."
    }
    if e.domain == NSCocoaErrorDomain && e.code == NSFileWriteNoPermissionError {
        return "Couldn't save the backup: Halite Vault can't save to that place. Choose another place."
    }
    return BackupFailure.text
}

/// §6's default line, also for the copy made for the share sheet failing to write.
public enum BackupFailure {
    public static let text = "Couldn't save the backup. Try again, or choose another place."
}

private func isOutOfSpace(_ e: NSError) -> Bool {
    (e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError)
        || (e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC))
}

/// Check backup file's result (vault.md §7a).
public enum BackupCheckCopy {
    public static let opens = "This backup opens with that passphrase."

    /// "It has all 12 accounts on this iPhone." / "3 accounts on this iPhone aren't in it."
    public static func detail(_ check: BackupCheck) -> String {
        let missing = check.missing.count
        let inBackup = Int(check.inBackup)
        if inBackup == 0 {
            switch Int(check.onPhone) {
            case 0: return "This backup has no accounts."
            case 1: return "This backup has no accounts. The account on this iPhone isn't in it."
            case let n: return "This backup has no accounts. The \(n) accounts on this iPhone aren't in it."
            }
        }
        switch (missing, Int(check.onPhone)) {
        case (_, 0): return "It has \(inBackup == 1 ? "1 account" : "\(inBackup) accounts"). There are none on this iPhone to compare with."
        case (0, 1): return "It has the account on this iPhone."
        case (0, let n): return "It has all \(n) accounts on this iPhone."
        case (1, _): return "1 account on this iPhone isn't in it."
        default: return "\(missing) accounts on this iPhone aren't in it."
        }
    }

    /// [Back up now] is offered when some accounts are missing.
    public static func offersBackUp(_ check: BackupCheck) -> Bool { !check.missing.isEmpty }
}
