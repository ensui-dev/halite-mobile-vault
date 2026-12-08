import Foundation
import XCTest
@testable import VaultModel

final class BackupFormTests: XCTestCase {
    func testTheCountShowsOnlyWhileTooShort() {
        var f = BackupForm()
        XCTAssertNil(f.count)
        f.passphrase = "correct"
        XCTAssertEqual(f.count, "7 of 12 characters")
        f.passphrase = "correct hors"
        XCTAssertNil(f.count)
    }

    func testAMismatchIsSaidOnceTheSecondIsComplete() {
        var f = BackupForm()
        f.passphrase = "correct horse"
        f.again = "correct"
        XCTAssertFalse(f.mismatch, "still typing")
        f.again = "correct horsf"
        XCTAssertTrue(f.mismatch)
        f.again = "correct horse"
        XCTAssertFalse(f.mismatch)
    }

    func testReadyNeedsLengthMatchAndTheTick() {
        var f = BackupForm()
        f.passphrase = "short"
        f.again = "short"
        f.acknowledged = true
        XCTAssertFalse(f.ready, "too short")
        f.passphrase = "correct horse battery"
        f.again = "correct horse battery"
        XCTAssertFalse(f.ready, "the change unticked it")
        f.acknowledged = true
        XCTAssertTrue(f.ready)
    }

    func testChangingEitherPassphraseUnticks() {
        var f = BackupForm()
        f.passphrase = "correct horse battery"
        f.again = "correct horse battery"
        f.acknowledged = true
        f.again = "correct horse batter"
        XCTAssertFalse(f.acknowledged)
        f.again = "correct horse battery"
        f.acknowledged = true
        f.passphrase = "correct horse battery!"
        XCTAssertFalse(f.acknowledged)
        f.acknowledged = true
        f.passphrase = "correct horse battery!"
        XCTAssertTrue(f.acknowledged, "setting the same text isn't a change")
    }

    func testFileNameIsTheLocalDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        let date = ISO8601DateFormatter().date(from: "2026-12-02T23:30:00Z")!
        XCTAssertEqual(Backup.fileName(on: date, calendar: cal), "halite-backup-2026-12-02.halb")
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(Backup.fileName(on: date, calendar: cal), "halite-backup-2026-12-03.halb")
    }

    func testSentences() {
        XCTAssertEqual(BackupOutcome.saved(name: "halite-backup-2026-12-02.halb", accounts: 3).detail, "halite-backup-2026-12-02.halb, 3 accounts.")
        XCTAssertEqual(BackupOutcome.saved(name: "b.halb", accounts: 1).detail, "b.halb, 1 account.")
        XCTAssertEqual(BackupOutcome.shared.title, "Backup handed to Share")
        XCTAssertEqual(Backup.staleSentence(notBackedUp: 2), "2 accounts aren't in your backup yet.")
        XCTAssertEqual(Backup.staleSentence(notBackedUp: 1), "1 account isn't in your backup yet.")
        XCTAssertEqual(Backup.staleSentence(notBackedUp: 0), "Recent changes aren't in your backup yet.")
        let space = "Couldn't save the backup: there isn't enough space there. Free some space, or choose another place."
        XCTAssertEqual(backupFailure(CocoaError(.fileWriteOutOfSpace)), space)
        XCTAssertEqual(backupFailure(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))), space)
        XCTAssertEqual(backupFailure(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                                             userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])),
                       space, "ENOSPC under a Cocoa error")
        XCTAssertEqual(backupFailure(CocoaError(.fileWriteNoPermission)),
                       "Couldn't save the backup: Halite Vault can't save to that place. Choose another place.")
        let other = "Couldn't save the backup. Try again, or choose another place."
        for e: Error in [CocoaError(.fileWriteUnknown), CocoaError(.fileWriteVolumeReadOnly), URLError(.notConnectedToInternet),
                         NSError(domain: "Other", code: 1, userInfo: [NSLocalizedDescriptionKey: "System words."])] {
            XCTAssertEqual(backupFailure(e), other, "\(e)")
        }
        XCTAssertNil(backupFailure(CocoaError(.userCancelled)), "a cancel shows nothing")
    }

    func testRestoreSentences() {
        XCTAssertEqual(Backup.restoredSentence(3), "Restored 3 accounts.")
        XCTAssertEqual(Backup.restoredSentence(1), "Restored 1 account.")
        let date = ISO8601DateFormatter().date(from: "2026-12-01T12:00:00Z")!
        XCTAssertEqual(Backup.fileLine(name: "halite-backup-2026-12-01.halb", date: date, locale: Locale(identifier: "en_GB")),
                       "halite-backup-2026-12-01.halb · 1 December 2026")
        XCTAssertEqual(Backup.fileLine(name: "b.halb", date: nil), "b.halb")
    }

    func testDatesAreEnglishInThePhonesRegionOrder() {
        let date = Date(timeIntervalSince1970: 1_796_644_800) // 7 December 2026, noon UTC
        func day(_ phone: String) -> String {
            var f = Date.FormatStyle(locale: Backup.textLocale(Locale(identifier: phone))).day().month(.wide).year()
            f.timeZone = TimeZone(identifier: "UTC")!
            return date.formatted(f)
        }
        XCTAssertEqual(day("ja_JP"), "December 7, 2026", "English inside the English sentence")
        XCTAssertEqual(day("en_GB"), "7 December 2026")
        XCTAssertEqual(day("pt_PT"), "7 December 2026")
        XCTAssertEqual(day("en_US"), "December 7, 2026")
    }

    func testFirstBackupWayOutForSeveralAccounts() {
        let two = Backup.deleteInstead(titles: ["GitHub", "Proton"])
        XCTAssertEqual(two.label, "Delete these 2 accounts instead")
        XCTAssertEqual(two.alert, ConfirmationCopy(title: "Delete these 2 accounts?",
            message: "GitHub and Proton. You'll need each service's setup link or QR code again to add them back.",
            button: "Delete 2 accounts"))
        XCTAssertTrue(Backup.deleteInstead(titles: ["GitHub", "Proton", "Mastodon"]).alert.message
            .hasPrefix("GitHub, Proton and Mastodon. "))
        XCTAssertTrue(Backup.deleteInstead(titles: ["GitHub", "Proton", "Mastodon", "Bank", "Mail"]).alert.message
            .hasPrefix("GitHub, Proton, Mastodon and 2 more. "))
    }

    func testDeleteAllWording() {
        let them = "Only a backup file can bring them back. Type “delete” to confirm."
        XCTAssertEqual(DeleteAll.copy(count: 12, only: nil),
                       ConfirmationCopy(title: "Delete all 12 accounts from this iPhone?", message: them, button: "Delete all accounts"))
        XCTAssertEqual(DeleteAll.copy(count: 1, only: confirmationName(title: "GitHub", account: "you@example.net", hasService: true)),
                       ConfirmationCopy(title: "Delete GitHub (you@example.net) from this iPhone?",
                                        message: "Only a backup file can bring it back. Type “delete” to confirm.",
                                        button: "Delete account"))
        XCTAssertEqual(DeleteAll.copy(count: nil, only: nil),
                       ConfirmationCopy(title: "Delete all accounts from this iPhone?", message: them, button: "Delete all accounts"))
        XCTAssertEqual(confirmationName(title: "you@example.net", account: "you@example.net", hasService: false), "you@example.net")
        XCTAssertTrue(DeleteAll.confirmed(" Delete "))
        XCTAssertFalse(DeleteAll.confirmed("delet"))
    }

    func testShareCopiesAreSwept() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("share-test-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let copy = try ShareFolder.file(named: "halite-backup-2026-12-07.halb", in: tmp)
        try Data("encrypted".utf8).write(to: copy)
        XCTAssertEqual(copy.deletingLastPathComponent().standardizedFileURL, ShareFolder.url(in: tmp).standardizedFileURL)
        let mode = try FileManager.default.attributesOfItem(atPath: ShareFolder.url(in: tmp).path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o700)
        ShareFolder.sweep(in: tmp)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ShareFolder.url(in: tmp).path))
        ShareFolder.sweep(in: tmp) // nothing left: no error
    }
}
