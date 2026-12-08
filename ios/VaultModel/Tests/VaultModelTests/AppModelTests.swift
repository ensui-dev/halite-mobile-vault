import Foundation
import HaliteCore
import XCTest
@testable import VaultModel

/// A key guard without hardware: "wraps" by reversing the bytes; tests set what happens.
final class FakeGuard: KeyGuard, @unchecked Sendable {
    var available: Availability = .ready
    var hasKey = false
    var unwrapError: KeyGuardError?
    var biometryChanged = false
    var reasons: [String] = []
    var createError: Error?
    var wrapError: Error?

    func availability() -> Availability { available }
    func keyExists() -> Bool { hasKey }
    func createKey() throws {
        if let createError { throw createError }
        hasKey = true
    }
    func deleteKey() { hasKey = false }
    func wrap(_ dataKey: Data) throws -> Data {
        if let wrapError { throw wrapError }
        return Data(dataKey.reversed())
    }
    func unwrap(_ wrapped: Data, reason: String) throws -> Unwrapped {
        reasons.append(reason)
        if let e = unwrapError { throw e }
        guard hasKey else { throw KeyGuardError.noKey }
        return Unwrapped(dataKey: Data(wrapped.reversed()), biometryChanged: biometryChanged)
    }
}

let github = "otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP&issuer=GitHub"
let bank = "otpauth://totp/Bank:me?secret=KRSXG5CTMVRXEZLU&issuer=Bank&period=60"

/// The app model on the real core (in a temporary folder) with a fake key guard.
@MainActor
final class AppModelTests: XCTestCase {
    var dir: String!
    var clock = Date(timeIntervalSince1970: 1_000_000_000)
    let keys = FakeGuard()

    override func setUp() async throws {
        dir = NSTemporaryDirectory() + "vault-" + UUID().uuidString
    }

    func model() -> AppModel { AppModel(store: CoreStore(dir: dir), guard: keys, now: { [unowned self] in clock }) }

    func testSetupUnlockAndLock() async {
        let m = model()
        XCTAssertEqual(m.phase, .setup)
        await m.setup()
        XCTAssertEqual(m.phase, .unlocked)
        XCTAssertNil(m.addLink(Data(github.utf8)))
        XCTAssertEqual(m.accountCount, 1)
        XCTAssertEqual(m.backupNeed, .first)
        m.lock()
        XCTAssertEqual(m.phase, .locked)
        XCTAssertTrue(m.accounts.isEmpty && m.codes.isEmpty)

        let again = model()
        XCTAssertEqual(again.phase, .locked)
        await again.unlock()
        XCTAssertEqual(again.phase, .unlocked)
        XCTAssertEqual(again.accounts.map(\.issuer), ["GitHub"])
        XCTAssertEqual(keys.reasons, ["Unlock Halite Vault"])
    }

    func testTheVaultFolderIsKeptOutOfDeviceBackups() async throws {
        func excluded() throws -> Bool? {
            try URL(fileURLWithPath: dir, isDirectory: true).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        func permissions() throws -> Int? {
            (try FileManager.default.attributesOfItem(atPath: dir)[.posixPermissions] as? NSNumber)?.intValue
        }
        let m = model()
        XCTAssertEqual(try excluded(), true, "excluded as soon as the store exists")
        XCTAssertEqual(try permissions(), 0o700, "owner-only, as the core makes it")
        // Even if it was cleared (an older install), creating the vault sets it again.
        var url = URL(fileURLWithPath: dir, isDirectory: true)
        var off = URLResourceValues()
        off.isExcludedFromBackup = false
        try url.setResourceValues(off)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir)
        await m.setup()
        XCTAssertEqual(m.phase, .unlocked)
        XCTAssertEqual(try excluded(), true)
        XCTAssertEqual(try permissions(), 0o700, "an existing 0755 folder is made owner-only")
        XCTAssertNil(m.addLink(Data(github.utf8)))
        XCTAssertEqual(try excluded(), true, "the vault's files live in the excluded folder")
        XCTAssertEqual(try permissions(), 0o700)
    }

    func testCancellingThePromptLeavesItLockedWithoutAMessage() async {
        await model().setup()
        let m = model()
        keys.unwrapError = .cancelled
        await m.unlock()
        XCTAssertEqual(m.phase, .locked)
        XCTAssertNil(m.status)
        XCTAssertFalse(m.busy)
    }

    func testNotInteractiveIsSilentAndTheAutomaticPromptIsDueAgain() async {
        await model().setup()
        let m = model()
        keys.unwrapError = .notInteractive
        let again = await m.autoUnlock()
        XCTAssertTrue(again, "tried again shortly")
        XCTAssertEqual(m.phase, .locked)
        XCTAssertNil(m.status, "never the system's text")
        keys.unwrapError = nil
        keys.hasKey = true
        let none = await m.autoUnlock()
        XCTAssertFalse(none)
        XCTAssertEqual(m.phase, .unlocked)
    }

    func testTheAutomaticPromptAsksOncePerReturnNotAfterACancel() async {
        await model().setup()
        let m = model()
        keys.reasons = []
        keys.unwrapError = .cancelled
        await m.autoUnlock()
        XCTAssertEqual(keys.reasons.count, 1, "at launch")
        // The prompt's own dismissal makes the app active again: no second prompt.
        await m.autoUnlock()
        XCTAssertEqual(keys.reasons.count, 1, "no loop after a cancel")
        // Away and back: a return, so it asks again.
        m.onBackground()
        m.onForeground()
        await m.autoUnlock()
        XCTAssertEqual(keys.reasons.count, 2)
    }

    func testLockNowWaitsForUnlockUntilTheNextReturn() async {
        await model().setup()
        let m = model()
        await m.autoUnlock()
        XCTAssertEqual(m.phase, .unlocked)
        m.onBackground()
        m.onForeground()
        m.lock()
        keys.reasons = []
        await m.autoUnlock()
        XCTAssertEqual(keys.reasons.count, 0, "after Lock now it waits for [Unlock]")
        XCTAssertEqual(m.phase, .locked)
        m.onBackground()
        m.onForeground()
        await m.autoUnlock()
        XCTAssertEqual(keys.reasons.count, 1, "the next return prompts by itself")
        XCTAssertEqual(m.phase, .unlocked)
    }

    func testUnlockFailedShowsVaultsLineAndClearsOnTheNextTry() async {
        await model().setup()
        let m = model()
        keys.unwrapError = .unlockFailed
        await m.unlock()
        XCTAssertEqual(m.phase, .locked)
        XCTAssertEqual(m.status, "Halite Vault couldn't unlock. Try again, and if it keeps failing, restart your iPhone.")
        keys.unwrapError = nil
        keys.hasKey = true
        await m.unlock()
        XCTAssertEqual(m.phase, .unlocked)
        XCTAssertNil(m.status)
    }

    func testRemovingThePasscodeMeansTheKeyIsLost() async {
        await model().setup()
        let m = model()
        keys.unwrapError = .noKey
        await m.unlock()
        XCTAssertEqual(m.phase, .keyLost)
        XCTAssertEqual(m.status, "This iPhone's passcode was removed, so the key that opens your accounts was deleted. Set a passcode, then restore them from your backup file.")
    }

    func testChangedFacesWarnOnceUntilDismissedOrLocked() async {
        await model().setup()
        let m = model()
        keys.biometryChanged = true
        await m.unlock()
        XCTAssertEqual(m.phase, .unlocked)
        XCTAssertTrue(m.biometryWarning)
        m.biometryWarningShown()
        m.dismissBiometryWarning()
        XCTAssertFalse(m.biometryWarning)
        await m.unlock()
        XCTAssertTrue(m.biometryWarning)
        m.biometryWarningShown()
        m.lock()
        XCTAssertFalse(m.biometryWarning)
        keys.biometryChanged = false
        await m.unlock()
        XCTAssertFalse(m.biometryWarning, "shown once: not again")
    }

    func testAChangeNoticedWhereTheBannerCantShowWaitsForTheApp() async {
        await model().setup()
        let shared = MemoryFlags()
        // The AutoFill extension unlocks after a face change; it has no banner.
        let ext = AppModel(store: CoreStore(dir: dir), guard: keys, flags: shared)
        keys.biometryChanged = true
        await ext.unlock()
        ext.lock()
        keys.biometryChanged = false   // recorded by the extension's unlock
        XCTAssertTrue(shared.biometryWarningPending)

        let app = AppModel(store: CoreStore(dir: dir), guard: keys, flags: shared)
        await app.unlock()
        XCTAssertTrue(app.biometryWarning, "the app shows it, with no second passcode")
        // Locked before Accounts showed it: still pending.
        app.lock()
        await app.unlock()
        XCTAssertTrue(app.biometryWarning)
        app.biometryWarningShown()
        app.lock()
        await app.unlock()
        XCTAssertFalse(app.biometryWarning, "once, and no duplicate")
    }

    func testNoPasscodeMeansNoSetup() async {
        keys.available = .noPasscode
        let m = model()
        XCTAssertFalse(m.needsPasscode, "not shown before Get started")
        await m.setup()
        XCTAssertEqual(m.phase, .setup)
        XCTAssertTrue(m.needsPasscode)
        XCTAssertNil(m.status, "the screen says it")
        m.passcodeCheck()
        XCTAssertTrue(m.needsPasscode, "still no passcode")
        keys.available = .ready
        m.passcodeCheck()
        XCTAssertFalse(m.needsPasscode, "leaves by itself once a passcode is set")

        keys.available = .noPasscode
        XCTAssertFalse(m.passcodeReady(), "Restore goes through it too")
        XCTAssertTrue(m.needsPasscode)
    }

    func testActionsReachingALockedVaultSayNothing() async throws {
        let m = model()
        await m.setup()
        XCTAssertNil(m.addLink(Data(github.utf8)))
        m.lock()
        // §1: never a "Halite Vault is locked." message; the lock screen is up, the action dropped.
        XCTAssertNil(m.addLink(Data(bank.utf8)))
        XCTAssertNil(m.deleteUnbackedUp())
        do {
            _ = try await m.backup(passphrase: Data("correct horse".utf8))
            XCTFail("no backup while locked")
        } catch {
            XCTAssertEqual(error as? ModelError, .locked)
            XCTAssertNil((error as? LocalizedError)?.errorDescription, "nothing to show")
        }
        await m.unlock()
        XCTAssertEqual(m.allAccounts().map(\.issuer), ["GitHub"], "nothing was added or deleted")
    }

    func testAKeySetupFailureSaysTryAgain() async {
        struct EnclaveRefused: Error {}
        keys.createError = EnclaveRefused()
        let m = model()
        await m.setup()
        XCTAssertEqual(m.phase, .setup)
        XCTAssertEqual(m.status, KeySetup.failed)
        keys.available = .unavailable
        keys.createError = nil
        await m.setup()
        XCTAssertEqual(m.status, KeySetup.failed, "no Secure Enclave says the same")
        keys.available = .ready
        await m.setup()
        XCTAssertNil(m.status, "Try again works once the key can be made")
    }

    func testAWrapFailureSaysTheSameNeverTheSystemsText() async {
        keys.wrapError = NSError(domain: NSOSStatusErrorDomain, code: -25293,
                                 userInfo: [NSLocalizedDescriptionKey: "System words."])
        let m = model()
        await m.setup()
        XCTAssertEqual(m.phase, .setup)
        XCTAssertEqual(m.status, KeySetup.failed)
        keys.wrapError = nil
        await m.setup()
        XCTAssertNil(m.status)
        XCTAssertEqual(m.phase, .unlocked)
    }

    func testTheNextCodeShowsInTheLastFiveSeconds() async {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        clock = Date(timeIntervalSince1970: 1_000_000_010) // 20 s into its 30 s window: 10 s left
        m.tick()
        XCTAssertTrue(m.next.isEmpty)
        clock = Date(timeIntervalSince1970: 1_000_000_016) // 4 s left
        m.tick()
        XCTAssertEqual(m.next.count, 1)
        XCTAssertNotEqual(m.next.values.first?.digits, m.codes.values.first?.digits)
    }

    func testSearchFiltersButKeepsTheCount() async {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        m.addLink(Data(bank.utf8))
        m.search("git")
        XCTAssertEqual(m.accounts.map(\.issuer), ["GitHub"])
        XCTAssertEqual(m.accountCount, 2)
        XCTAssertEqual(Countdown.mainPeriod(m.codes.values.map { Int($0.period) }), 30)
    }

    func testAutoLockAfterAMinuteAway() async {
        let m = model()
        await m.setup()
        m.onBackground()
        clock += 59
        XCTAssertFalse(m.onForeground())
        XCTAssertEqual(m.phase, .unlocked)
        m.onBackground()
        clock += 60
        XCTAssertTrue(m.onForeground())
        XCTAssertEqual(m.phase, .locked)
        XCTAssertTrue(m.lockedAfterAway)
    }

    func testBackupRestoreAndMerge() async throws {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        XCTAssertNil(m.lastBackupAt)
        let file = try await m.backup(passphrase: Data("correct horse battery".utf8))
        m.backupDone()
        XCTAssertEqual(m.backupNeed, .none)
        XCTAssertEqual(m.lastBackupAt, clock, "Settings shows the day")
        XCTAssertTrue(m.shouldOfferReminders(granted: false))

        // Restore onto a new phone.
        dir = NSTemporaryDirectory() + "vault-" + UUID().uuidString
        let other = model()
        let count = try await other.readBackup(file: file, passphrase: Data("correct horse battery".utf8))
        XCTAssertEqual(count, 1)
        await other.restore()
        XCTAssertEqual(other.phase, .unlocked)
        XCTAssertEqual(other.notice, "Restored 1 account.")
        other.noticeShown()
        XCTAssertNil(other.notice)
        XCTAssertEqual(other.accounts.map(\.issuer), ["GitHub"])

        // Merging the same backup adds nothing.
        other.addLink(Data(bank.utf8))
        _ = try await other.readBackup(file: file, passphrase: Data("correct horse battery".utf8))
        let merged = try await other.mergeRestored()
        XCTAssertEqual(merged, Merged(added: 0, alreadyHere: 1))
        XCTAssertEqual(merged.sentence, "That account was already here.")
    }

    func testTheStaleBannerCountsAccountsNotInTheBackup() async throws {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        _ = try await m.backup(passphrase: Data("correct horse battery".utf8))
        m.backupDone()
        XCTAssertEqual(m.notBackedUp, 0)
        m.addLink(Data(bank.utf8))
        XCTAssertEqual(m.backupNeed, .stale)
        XCTAssertEqual(m.notBackedUp, 1)
        m.lock()
        XCTAssertEqual(m.notBackedUp, 0, "nothing stays when locked")
    }

    func testTheDamagedCopyHintComesOnTheSecondWrongPassphraseForOneFile() async throws {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        let file = try await m.backup(passphrase: Data("correct horse battery".utf8))
        m.backupFileChosen()
        for attempt in 1...3 {
            do {
                _ = try await m.readBackup(file: file, passphrase: Data("wrong passphrase!".utf8))
                XCTFail("a wrong passphrase opened the backup")
            } catch {
                XCTAssertTrue(isWrongPassphrase(error))
                XCTAssertEqual(describe(error), "That passphrase doesn't open this backup.")
            }
            XCTAssertEqual(m.restoreHint != nil, attempt >= 2, "attempt \(attempt)")
        }
        XCTAssertEqual(m.restoreHint, "If you're sure of the passphrase, this copy may be damaged. Try another copy of the backup.")
        m.backupFileChosen()
        XCTAssertNil(m.restoreHint, "another file starts again")
        _ = try? await m.readBackup(file: file, passphrase: Data("wrong passphrase!".utf8))
        XCTAssertNil(m.restoreHint, "one wrong passphrase on the new file")
        // Another kind of error doesn't count.
        do {
            _ = try await m.readBackup(file: Data("not a backup at all".utf8), passphrase: Data("wrong passphrase!".utf8))
        } catch {
            XCTAssertEqual(describe(error), "That file isn't a Halite Vault backup.")
        }
        XCTAssertNil(m.restoreHint)
    }

    func testTheFirstBackupsWayOutDeletesTheNewAccounts() async {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        XCTAssertNil(m.deleteUnbackedUp())
        XCTAssertEqual(m.accountCount, 0)
    }

    func testStartOverDeletesTheVaultAndTheKey() async {
        let m = model()
        await m.setup()
        await m.startOver()
        XCTAssertEqual(m.phase, .setup)
        XCTAssertFalse(keys.hasKey)
        XCTAssertEqual(model().phase, .setup)
    }

    func testCoreErrorsShowTheirSentenceNotTheirType() async {
        let m = model()
        await m.setup()
        let message = m.addLink(Data("https://example.net".utf8))
        XCTAssertNotNil(message)
        XCTAssertFalse(message!.contains("CoreError"), message!)
        XCTAssertFalse(message!.contains("message:"), message!)
        m.addLink(Data(github.utf8))
        XCTAssertEqual(m.addLink(Data(github.utf8)), "This account is already in Halite Vault.")
    }

    func testCheckBackupComparesWithoutChangingAnything() async throws {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        let file = try await m.backup(passphrase: Data("correct horse battery".utf8))
        m.backupDone()

        var c = try await { _ = try await m.readBackup(file: file, passphrase: Data("correct horse battery".utf8)); return try await m.checkRestored() }()
        XCTAssertEqual(BackupCheckCopy.detail(c), "It has the account on this iPhone.")
        XCTAssertFalse(BackupCheckCopy.offersBackUp(c))

        m.addLink(Data(bank.utf8))
        _ = try await m.readBackup(file: file, passphrase: Data("correct horse battery".utf8))
        c = try await m.checkRestored()
        XCTAssertEqual(c.inBackup, 1)
        XCTAssertEqual(c.onPhone, 2)
        XCTAssertEqual(BackupCheckCopy.detail(c), "1 account on this iPhone isn't in it.")
        XCTAssertTrue(BackupCheckCopy.offersBackUp(c))
        XCTAssertEqual(m.accounts.count, 2, "nothing on the phone changes")
        XCTAssertEqual(m.backupNeed, .stale)

        // The backup is forgotten after a check: merging now needs it read again.
        do { _ = try await m.mergeRestored(); XCTFail("no backup left to merge") } catch {}

        // A wrong passphrase twice gives the second-try hint, as in Restore.
        m.backupFileChosen()
        for _ in 0..<2 { _ = try? await m.readBackup(file: file, passphrase: Data("wrong passphrase!".utf8)) }
        XCTAssertNotNil(m.restoreHint)
    }

    func testCheckSentences() {
        func check(_ inBackup: UInt32, _ phone: UInt32, missing: Int) -> BackupCheck {
            BackupCheck(inBackup: inBackup, onPhone: phone, missing: (0..<missing).map(UInt64.init))
        }
        XCTAssertEqual(BackupCheckCopy.detail(check(12, 12, missing: 0)), "It has all 12 accounts on this iPhone.")
        XCTAssertEqual(BackupCheckCopy.detail(check(1, 1, missing: 0)), "It has the account on this iPhone.")
        XCTAssertEqual(BackupCheckCopy.detail(check(9, 12, missing: 3)), "3 accounts on this iPhone aren't in it.")
        XCTAssertEqual(BackupCheckCopy.detail(check(12, 0, missing: 0)), "It has 12 accounts. There are none on this iPhone to compare with.")
        XCTAssertEqual(BackupCheckCopy.detail(check(1, 0, missing: 0)), "It has 1 account. There are none on this iPhone to compare with.")
        XCTAssertEqual(BackupCheckCopy.detail(check(0, 0, missing: 0)), "This backup has no accounts.")
        XCTAssertEqual(BackupCheckCopy.detail(check(0, 12, missing: 12)), "This backup has no accounts. The 12 accounts on this iPhone aren't in it.")
        XCTAssertEqual(BackupCheckCopy.detail(check(0, 1, missing: 1)), "This backup has no accounts. The account on this iPhone isn't in it.")
        XCTAssertFalse(BackupCheckCopy.offersBackUp(check(0, 0, missing: 0)))
        XCTAssertTrue(BackupCheckCopy.offersBackUp(check(0, 2, missing: 2)), "an empty backup lacks the phone's accounts")
    }

    func testWebsiteIsShortenedOrRefusedWithTheCoresSentence() async {
        let m = model()
        await m.setup()
        m.addLink(Data(github.utf8))
        let id = m.accounts[0].id
        XCTAssertNil(m.setWebsite(id: id, website: " https://github.com/login "))
        XCTAssertEqual(m.accounts[0].websiteDisplay, "github.com")
        let refused = m.setWebsite(id: id, website: "not a website")
        XCTAssertNotNil(refused)
        XCTAssertEqual(m.accounts[0].websiteDisplay, "github.com", "nothing changed")
        XCTAssertNil(m.setWebsite(id: id, website: ""))
        XCTAssertEqual(m.accounts[0].websiteDisplay, "", "empty clears it")
    }

    func testTheVaultFolderMovesToTheAppGroupOnce() async throws {
        let files = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory() + "move-" + UUID().uuidString, isDirectory: true)
        let old = root.appendingPathComponent("app/vault", isDirectory: true)
        let new = root.appendingPathComponent("group/Library/Application Support/vault", isDirectory: true)

        // A vault at the old place, with an account.
        let m = AppModel(store: CoreStore(dir: old.path), guard: keys)
        await m.setup()
        m.addLink(Data(github.utf8))
        m.lock()

        XCTAssertEqual(VaultFolder.resolve(old: old, new: new), new)
        XCTAssertFalse(files.fileExists(atPath: old.path), "moved, not copied")
        let moved = AppModel(store: CoreStore(dir: new.path), guard: keys)
        XCTAssertEqual(moved.phase, .locked, "the vault is found at the new place")
        await moved.unlock()
        XCTAssertEqual(moved.accounts.map(\.issuer), ["GitHub"], "and opens with its accounts")
        moved.lock()

        // Again: nothing to move, the new place stays.
        XCTAssertEqual(VaultFolder.resolve(old: old, new: new), new)

        // An empty new folder (made earlier) gets the old one's files.
        let old2 = root.appendingPathComponent("app2/vault", isDirectory: true)
        let new2 = root.appendingPathComponent("group2/vault", isDirectory: true)
        try files.createDirectory(at: old2, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: old2.appendingPathComponent("vault"))
        try files.createDirectory(at: new2, withIntermediateDirectories: true)
        XCTAssertEqual(VaultFolder.resolve(old: old2, new: new2), new2)
        XCTAssertTrue(files.fileExists(atPath: new2.appendingPathComponent("vault").path))
        XCTAssertFalse(files.fileExists(atPath: old2.path))

        // A non-empty new folder is never overwritten; with both there, the new one is used.
        let old3 = root.appendingPathComponent("app3/vault", isDirectory: true)
        let new3 = root.appendingPathComponent("group3/vault", isDirectory: true)
        for (d, text) in [(old3, "old"), (new3, "new")] {
            try files.createDirectory(at: d, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: d.appendingPathComponent("vault"))
        }
        XCTAssertEqual(VaultFolder.resolve(old: old3, new: new3), new3)
        XCTAssertEqual(try String(contentsOf: new3.appendingPathComponent("vault"), encoding: .utf8), "new")
        XCTAssertTrue(files.fileExists(atPath: old3.path), "left alone")
    }

    func testBackInFrontTheRowsFollowAnotherProcesssChanges() async {
        let app = model()
        await app.setup()
        app.addLink(Data(github.utf8))
        let id = app.accounts[0].id
        // The extension's own session on the same folder.
        let ext = model()
        await ext.unlock()
        XCTAssertNil(ext.setWebsite(id: id, website: "github.com"))

        app.onBackground()
        XCTAssertFalse(app.onForeground(), "back within the minute: not locked")
        XCTAssertEqual(app.accounts[0].websiteDisplay, "github.com", "the row shows the extension's change")

        // The app's own change after that keeps the extension's website.
        XCTAssertNil(app.edit(id: id, issuer: "GitHub", account: "me2"))
        XCTAssertEqual(ext.accounts.isEmpty, false)
        let fresh = model()
        await fresh.unlock()
        XCTAssertEqual(fresh.accounts[0].websiteDisplay, "github.com")
        XCTAssertEqual(fresh.accounts[0].account, "me2")

        // Deleted elsewhere meanwhile: the app locks.
        await ext.startOver()
        app.onBackground()
        XCTAssertTrue(app.onForeground())
        XCTAssertNotEqual(app.phase, .unlocked)
    }

    func testTheSystemsAutoFillListHasOnlyWebsitesAndServices() async {
        let list = RecordedAutoFill()
        let m = AppModel(store: CoreStore(dir: dir), guard: keys, autoFill: list, now: { [unowned self] in clock })
        await m.setup()
        m.addLink(Data(github.utf8))
        let id = m.accounts[0].id
        await m.autoFillSynced()
        let v1 = await list.lists.last
        XCTAssertEqual(v1, [], "no website: not in the list")
        let before = await list.lists.count

        XCTAssertNil(m.setWebsite(id: id, website: "GitHub.com"))
        await m.autoFillSynced()
        let v2 = await list.lists.last
        XCTAssertEqual(v2, [AutoFillEntry(id: id, website: "github.com", service: "GitHub")],
                       "the website as AutoFill matches it, the service name, never the account")
        let afterWebsite = await list.lists.count
        XCTAssertEqual(afterWebsite, before + 1)

        // Codes refresh every second; the list is only replaced when it changes.
        m.tick()
        m.tick()
        await m.autoFillSynced()
        let v3 = await list.lists.count
        XCTAssertEqual(v3, afterWebsite)

        // Once per unlock, whatever it held.
        m.lock()
        await m.unlock()
        await m.autoFillSynced()
        let v4 = await list.lists.count
        XCTAssertEqual(v4, afterWebsite + 1)

        // Turned on in the system's settings: sent again now.
        m.autoFillTurnedOn()
        await m.autoFillSynced()
        let v5 = await list.lists.count
        XCTAssertEqual(v5, afterWebsite + 2)

        XCTAssertNil(m.remove(id: id))
        await m.autoFillSynced()
        let v6 = await list.lists.last
        XCTAssertEqual(v6, [], "a deleted account leaves the list")

        await m.startOver()
        await m.autoFillSynced()
        let v7 = await list.removedAll
        XCTAssertEqual(v7, 1)
    }

    func testMergedSentences() {
        XCTAssertEqual(Merged(added: 0, alreadyHere: 0).sentence, "This backup has no accounts.")
        XCTAssertEqual(Merged(added: 0, alreadyHere: 3).sentence, "All 3 accounts were already here.")
        XCTAssertEqual(Merged(added: 1, alreadyHere: 0).sentence, "Added 1 account.")
        XCTAssertEqual(Merged(added: 2, alreadyHere: 1).sentence, "Added 2 accounts. 1 was already here.")
    }

    func testTheReminderIsPlannedAMonthOnWithTheChangesSentence() async throws {
        let store = MemoryReminderStore()
        let m = AppModel(store: CoreStore(dir: dir), guard: keys, reminders: store, now: { [unowned self] in clock })
        await m.setup()
        m.addLink(Data(github.utf8))
        XCTAssertNil(m.reminderPlan, "no reminder before a first backup")
        _ = try await m.backup(passphrase: Data("correct horse battery".utf8))
        m.backupDone()
        XCTAssertNil(m.reminderPlan, "nothing to back up")

        m.addLink(Data(bank.utf8))
        let month: TimeInterval = 30 * 86400
        XCTAssertEqual(m.reminderPlan, ReminderPlan(date: clock + month, body: "1 account isn't in your backup yet."))
        clock += 3600
        m.tick()
        XCTAssertEqual(m.reminderPlan?.date, clock - 3600 + month, "the time passing doesn't move it")

        m.reminderShown(at: clock + month)
        XCTAssertEqual(m.reminderPlan?.date, clock + 2 * month, "a month after the last reminder")

        m.remindersEnabled = false
        XCTAssertNil(m.reminderPlan)
        m.remindersEnabled = true
        XCTAssertNotNil(m.reminderPlan)

        m.lock()
        XCTAssertNotNil(AppModel(store: CoreStore(dir: dir), guard: keys, reminders: store).reminderPlan, "known while locked")

        await m.startOver()
        XCTAssertNil(m.reminderPlan, "start over: nothing to remind about")
        XCTAssertNil(m.lastBackupAt)
        XCTAssertTrue(store.load().enabled)
    }

    func testReminderIsDueMonthlyOnlyForChanges() {
        var r = ReminderState()
        let t = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(r.due(at: t))
        r.lastBackupAt = t
        r.changed = true
        XCTAssertFalse(r.due(at: t + 29 * 86400))
        XCTAssertTrue(r.due(at: t + 30 * 86400))
        r.lastRemindedAt = t + 30 * 86400
        XCTAssertFalse(r.due(at: t + 31 * 86400))
    }
}

/// The system's AutoFill list, recorded.
actor RecordedAutoFill: AutoFillIdentities {
    private(set) var lists: [[AutoFillEntry]] = []
    private(set) var removedAll = 0
    func replace(with entries: [AutoFillEntry]) async { lists.append(entries) }
    func removeAll() async { removedAll += 1 }
}
