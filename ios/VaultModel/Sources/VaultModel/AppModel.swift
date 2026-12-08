import Foundation
import HaliteCore
import Observation

/// Where the vault is.
public enum Phase: Sendable { case setup, locked, keyLost, unlocked }

/// How long the app may stay in the background before it locks itself (decision D31).
public let autoLockAfter: TimeInterval = 60

/// The next code shows in a code's last 5 seconds (DM10).
public let nextCodeSeconds = 5

/// Halite Vault's logic for iOS, without any UI: the phases, the key guard around the data key,
/// and the account operations on the Rust core. The same rules as the Android app's AppModel;
/// the screens observe it. Slow work (the core's Argon2id, the system prompt, file I/O) runs off
/// the main actor.
@MainActor
@Observable
public final class AppModel {
    public private(set) var phase: Phase
    /// A system prompt (or slow work) is under way.
    public private(set) var busy = false
    /// vault.md §1: [Get started] or [Restore from backup file] found no passcode. The "Set a
    /// passcode" screen shows until one is set (`passcodeCheck()` when the app comes back).
    public private(set) var needsPasscode = false
    /// The outcome of setup, unlock or restore, shown on those screens.
    public private(set) var status: String?
    public private(set) var accounts: [AccountInfo] = []
    public private(set) var codes: [UInt64: CodeInfo] = [:]
    /// In a code's last `nextCodeSeconds`, the code that follows it (DM10).
    public private(set) var next: [UInt64: CodeInfo] = [:]
    public private(set) var query = ""
    public private(set) var backupNeed: BackupNeed = .none
    /// Accounts not in the last backup (for the stale banner's sentence).
    public private(set) var notBackedUp = 0
    /// When the last backup was saved or restored from (Settings → Back up now); nil = never.
    public private(set) var lastBackupAt: Date?
    /// Accounts in the vault (the list may be filtered by the search).
    public private(set) var accountCount = 0
    /// The last lock was the 1-minute auto-lock (the lock screen says so).
    public private(set) var lockedAfterAway = false
    /// Under Restore's error, from the second wrong passphrase on the same file (vault.md §7).
    public private(set) var restoreHint: String?
    @ObservationIgnored private var wrongPassphrases = 0
    /// Face ID or Touch ID changed since the last unlock (DM29): Accounts warns once, until
    /// dismissed or locked.
    public private(set) var biometryWarning = false
    /// A one-off sentence for Accounts ("Restored 3 accounts."), until `noticeShown()`.
    public private(set) var notice: String?
    /// Accounts just added, shown with a fading highlight until `highlightShown()`.
    public private(set) var highlighted: Set<UInt64> = []

    @ObservationIgnored private let store: Store
    @ObservationIgnored private let guardKey: KeyGuard
    @ObservationIgnored private let reminders: ReminderStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let autoFill: AutoFillIdentities
    @ObservationIgnored private let flags: SharedFlags
    /// What was last handed to the system's list (nil: not since this unlock), so it's replaced
    /// only when it changes, one replacement after another.
    @ObservationIgnored private var registered: [AutoFillEntry]?
    @ObservationIgnored private var autoFillSync: Task<Void, Never>?
    @ObservationIgnored private var vault: OpenVault?
    @ObservationIgnored private var leftAt: Date?
    /// Pattern 17: the Locked screen prompts by itself once per return (at launch, and after the
    /// app was in the background), not again after a cancel, so it never loops.
    @ObservationIgnored private var autoUnlockDue = true

    public init(store: Store, guard guardKey: KeyGuard, reminders: ReminderStore = MemoryReminderStore(),
                autoFill: AutoFillIdentities = NoAutoFill(), flags: SharedFlags = MemoryFlags(),
                now: @escaping () -> Date = Date.init) {
        self.store = store
        self.autoFill = autoFill
        self.flags = flags
        self.guardKey = guardKey
        self.reminders = reminders
        self.now = now
        phase = store.exists() ? .locked : .setup
        // Known while locked too: the state is kept outside the vault.
        planReminder()
    }

    // MARK: Codes

    private func refresh() {
        guard let v = vault else { return }
        do {
            let all = try v.accounts(query: "")
            let need = try v.backupNeed()
            let seconds = UInt64(now().timeIntervalSince1970)
            let current = Dictionary(try v.codes(unixTime: seconds).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            // Codes ending within nextCodeSeconds: the next window starts by then and lasts at
            // least 30 s, so the codes at that moment are each one's next code.
            let ending = Set(current.values.filter { Int($0.secondsLeft) <= nextCodeSeconds }.map(\.id))
            let nextCodes = ending.isEmpty ? [:] : Dictionary(
                try v.codes(unixTime: seconds + UInt64(nextCodeSeconds)).filter { ending.contains($0.id) }.map { ($0.id, $0) },
                uniquingKeysWith: { a, _ in a })
            if next != nextCodes { next = nextCodes }
            // Observation notifies on every assignment, equal or not: only the codes change each
            // second, so everything else is set only when it changes. Otherwise every view that
            // reads it (the toolbar's menu included) is rebuilt every second, and a tap on an open
            // menu can be lost.
            let shown = query.isEmpty ? all : try v.accounts(query: query)
            if accounts != shown { accounts = shown }
            if accountCount != all.count { accountCount = all.count }
            syncAutoFill(AutoFillEntry.entries(all))
            codes = current
            if backupNeed != need { backupNeed = need }
            // What the locked-vault reminder check needs (DM9): no names, just whether and how many.
            var r = reminders.load()
            let notBackedUp = all.filter { !r.backedUp.contains($0.id) }.count
            let changed = need != .none
            if self.notBackedUp != notBackedUp { self.notBackedUp = notBackedUp }
            if lastBackupAt != r.lastBackupAt { lastBackupAt = r.lastBackupAt }
            if r.changed != changed || r.notBackedUp != notBackedUp {
                r.changed = changed
                r.notBackedUp = notBackedUp
                reminders.save(r)
            }
            planReminder()
        } catch {
            status = describe(error)
        }
    }

    /// New codes (call every second while the codes are on screen).
    public func tick() { refresh() }

    public func search(_ text: String) {
        query = text
        refresh()
    }

    // MARK: Setup, unlock, lock

    private func opened(_ v: OpenVault) {
        vault = v
        phase = .unlocked
        status = nil
        lockedAfterAway = false
        autoUnlockDue = false
        query = ""
        highlighted = []
        // Once per unlock, the system's list is brought up to date whatever it held.
        registered = nil
        refresh()
    }

    private func failed(_ error: Error) {
        busy = false
        switch error {
        case KeyGuardError.cancelled: status = nil
        // Asked for before the app could show the prompt: nothing to show, and the automatic
        // prompt is due again.
        case KeyGuardError.notInteractive:
            status = nil
            autoUnlockDue = true
        case KeyGuardError.noKey:
            phase = .keyLost
            status = describe(error)
        default: status = describe(error)
        }
    }

    private func guardedBusy(_ work: () async throws -> Void) async {
        if busy { return }
        busy = true
        status = nil
        do {
            try await work()
            busy = false
        } catch {
            failed(error)
        }
    }

    /// A new key, the data key wrapped with it, and the new vault built with both.
    private func newVault(_ build: @escaping @Sendable (Store, Data, Data) throws -> OpenVault) async throws {
        switch guardKey.availability() {
        case .ready: break
        case .noPasscode:
            needsPasscode = true
            throw KeyGuardError.cancelled
        case .unavailable: throw ModelError.message(KeySetup.failed)
        }
        let g = guardKey, s = SendableStore(store)
        // §1 (ux/mobile 33fdc21): every setup failure but the missing passcode is "couldn't set up
        // its key", including the Secure Enclave failing to wrap the data key; never the system's
        // text. Building the vault keeps the core's own sentences (a restore's are its §7 lines).
        let v = try await Task.detached {
            let failed = ModelError.message(KeySetup.failed)
            do { try g.createKey() } catch { throw failed }
            var key: Data
            do { key = try s.store.newDataKey() } catch { throw failed }
            defer { key.resetBytes(in: 0..<key.count) }
            let wrapped: Data
            do { wrapped = try g.wrap(key) } catch { throw failed }
            do {
                return SendableVault(try build(s.store, key, wrapped))
            } catch let e where !(e is CoreError) {
                throw failed
            }
        }.value
        opened(v.vault)
    }

    /// Before restoring: true if there's a passcode to keep the restored key behind; otherwise
    /// the "Set a passcode" screen shows (§1, §2).
    public func passcodeReady() -> Bool {
        if guardKey.availability() == .noPasscode {
            needsPasscode = true
            return false
        }
        return true
    }

    /// The app is back (maybe from Settings): the "Set a passcode" screen leaves once one is set.
    public func passcodeCheck() {
        if needsPasscode && guardKey.availability() != .noPasscode { needsPasscode = false }
    }

    /// Setup: a new empty vault.
    public func setup() async {
        await guardedBusy { try await newVault { s, k, w in try s.create(dataKey: k, wrappedKey: w) } }
    }

    /// Unlock: the system prompt opens the wrapped key, the core opens the vault.
    public func unlock() async {
        await guardedBusy {
            let g = guardKey, s = SendableStore(store)
            let (v, changed) = try await Task.detached {
                let wrapped = try s.store.wrappedKey()
                var u = try g.unwrap(wrapped, reason: "Unlock Halite Vault")
                defer { u.dataKey.resetBytes(in: 0..<u.dataKey.count) }
                return (SendableVault(try s.store.open(dataKey: u.dataKey)), u.biometryChanged)
            }.value
            opened(v.vault)
            // Kept until Accounts has shown it (biometryWarningShown), here or after the
            // AutoFill extension noticed the change.
            if changed { flags.biometryWarningPending = true }
            biometryWarning = flags.biometryWarningPending
        }
    }

    /// The Locked screen's own prompt, called once the app is active: unlocks if a prompt is due
    /// (see autoUnlockDue). True if it should be tried again shortly, because the system said the
    /// app couldn't show a prompt yet.
    @discardableResult
    public func autoUnlock() async -> Bool {
        guard phase == .locked, autoUnlockDue, !busy else { return false }
        autoUnlockDue = false
        await unlock()
        return phase == .locked && autoUnlockDue
    }

    /// Locks: the core wipes the key and the accounts; nothing stays on screen.
    /// "Lock now" (and the AutoFill sheet's end): no prompt by itself, since the person just chose to
    /// lock (§2, ux/mobile 33fdc21); it waits for [Unlock] until the next return.
    public func lock() {
        lock(afterAway: false)
        autoUnlockDue = false
    }

    private func lock(afterAway: Bool) {
        vault?.lock()
        vault = nil
        accounts = []
        codes = [:]
        next = [:]
        query = ""
        highlighted = []
        accountCount = 0
        backupNeed = .none
        notBackedUp = 0
        notice = nil
        biometryWarning = false
        status = nil
        busy = false
        lockedAfterAway = afterAway
        phase = store.exists() ? .locked : .setup
    }

    /// Deletes the vault and its key (after the person confirmed).
    public func startOver() async {
        lock()
        let s = SendableStore(store)
        try? await Task.detached { try s.store.delete() }.value
        guardKey.deleteKey()
        registered = nil
        let previous = autoFillSync
        let identities = autoFill
        autoFillSync = Task { await previous?.value; await identities.removeAll() }
        // Nothing left to back up: no reminder, no last backup. The switch and the one-time
        // permission offer stay as they were.
        var r = reminders.load()
        r.lastBackupAt = nil
        r.backedUp = []
        r.changed = false
        r.notBackedUp = 0
        r.lastRemindedAt = nil
        reminders.save(r)
        lastBackupAt = nil
        notBackedUp = 0
        planReminder()
        phase = .setup
    }

    // MARK: AutoFill

    private func syncAutoFill(_ entries: [AutoFillEntry]) {
        guard entries != registered else { return }
        registered = entries
        let previous = autoFillSync
        let identities = autoFill
        autoFillSync = Task { await previous?.value; await identities.replace(with: entries) }
    }

    /// AutoFill was just turned on for Halite Vault: the list goes to the system now (when the
    /// vault is open; otherwise at the next unlock).
    public func autoFillTurnedOn() {
        registered = nil
        refresh()
    }

    /// Waits for the system's list to be up to date (tests).
    public func autoFillSynced() async { await autoFillSync?.value }

    // MARK: Accounts

    /// Adds a pasted, scanned or typed link. Returns an error to show, or nil.
    @discardableResult
    public func addLink(_ link: Data) -> String? {
        var link = link
        defer { link.resetBytes(in: 0..<link.count) }
        // Locked under the sheet: nothing happens; the lock screen is up (§1).
        guard let v = vault else { return nil }
        do {
            let id = try v.addLink(link)
            refresh()
            highlighted = [id]
            return nil
        } catch {
            return describe(error)
        }
    }

    /// The scanner's frame reader, while the vault is open.
    public func frameScanner() -> FrameScanner? { vault.map(FrameScanner.init) }

    /// The scanner added an account: Accounts shows it highlighted.
    public func scanned(_ id: UInt64) {
        refresh()
        highlighted = [id]
    }

    public func edit(id: UInt64, issuer: String, account: String) -> String? {
        attempt { try vault?.edit(id: id, issuer: issuer, account: account) }
    }

    /// An account's Website (vault.md §5, DM26): the core shortens a pasted address to the
    /// website and refuses what can't be one. Returns the core's sentence to show, or nil.
    public func setWebsite(id: UInt64, website: String) -> String? {
        attempt { try vault?.setWebsite(id: id, website: website.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    public func remove(id: UInt64) -> String? {
        attempt { try vault?.remove(id: id) }
    }

    /// The required first backup's only way out (DM12): deletes the accounts it would back up.
    public func deleteUnbackedUp() -> String? {
        guard let v = vault else { return nil }
        return attempt {
            if try v.backupNeed() == .first { for a in try v.accounts(query: "") { try v.remove(id: a.id) } }
        }
    }

    private func attempt(_ f: () throws -> Void) -> String? {
        do {
            try f()
            refresh()
            return nil
        } catch {
            return describe(error)
        }
    }

    public func highlightShown() { highlighted = [] }

    public func noticeShown() { notice = nil }

    public func dismissBiometryWarning() { biometryWarning = false }

    /// Accounts' banner appeared: no other unlock shows it again.
    public func biometryWarningShown() { flags.biometryWarningPending = false }

    /// AutoFill's matches for a page at `host` (empty when locked).
    public func accounts(forHost host: String) -> [AccountInfo] {
        (try? vault?.accountsForHost(host)) ?? []
    }

    /// Every account, unfiltered by the search (AutoFill's sheet).
    public func allAccounts() -> [AccountInfo] { (try? vault?.accounts(query: "")) ?? [] }

    // MARK: Backup and restore

    /// An encrypted backup (Argon2id, off the main actor).
    public func backup(passphrase: Data) async throws -> Data {
        guard let v = vault else { throw ModelError.locked }
        let sv = SendableVault(v)
        return try await Task.detached {
            var p = passphrase
            defer { p.resetBytes(in: 0..<p.count) }
            return try sv.vault.backup(passphrase: p)
        }.value
    }

    /// The backup file is safely saved.
    public func backupDone() {
        try? vault?.backupDone()
        backedUpNow()
        refresh()
    }

    /// A backup file was chosen for Restore: the wrong-passphrase count starts again.
    public func backupFileChosen() {
        wrongPassphrases = 0
        restoreHint = nil
    }

    /// Restore, step 1: reads the backup (Argon2id). Returns how many accounts it holds.
    public func readBackup(file: Data, passphrase: Data) async throws -> Int {
        let s = SendableStore(store)
        do {
            return try await Task.detached {
                var p = passphrase
                defer { p.resetBytes(in: 0..<p.count) }
                return try s.store.readBackup(file: file, passphrase: p)
            }.value
        } catch {
            // By the error's kind, not its text (the core's sentence changes in 0.3.0).
            if isWrongPassphrase(error) {
                wrongPassphrases += 1
                if wrongPassphrases >= 2 {
                    restoreHint = "If you're sure of the passphrase, this copy may be damaged. Try another copy of the backup."
                }
            }
            throw error
        }
    }

    /// Restore, step 2: a new key and a new vault with the backup's accounts.
    public func restore() async {
        vault?.lock()
        vault = nil
        await guardedBusy {
            try await newVault { s, k, w in try s.createRestored(dataKey: k, wrappedKey: w) }
            backedUpNow()
            notice = Backup.restoredSentence(accountCount)
        }
    }

    /// Restoring from Settings (DM13), after `readBackup`: adds the accounts that aren't here yet.
    public func mergeRestored() async throws -> Merged {
        guard let v = vault else { throw ModelError.locked }
        let before = Set(try v.accounts(query: "").map(\.id))
        let s = SendableStore(store), sv = SendableVault(v)
        let merged = try await Task.detached { try s.store.mergeRestored(into: sv.vault) }.value
        refresh()
        highlighted = Set(try v.accounts(query: "").map(\.id)).subtracting(before)
        return merged
    }

    /// Check backup file (§7a), after `readBackup`: how the backup compares with this phone.
    /// Nothing here changes.
    public func checkRestored() async throws -> BackupCheck {
        guard let v = vault else { throw ModelError.locked }
        let s = SendableStore(store), sv = SendableVault(v)
        return try await Task.detached { try s.store.checkRestored(against: sv.vault) }.value
    }

    /// Every account is in a backup now (saved, or restored from one).
    private func backedUpNow() {
        guard let ids = try? vault?.accounts(query: "").map(\.id) else { return }
        var r = reminders.load()
        r.lastBackupAt = now()
        r.backedUp = Set(ids)
        r.changed = false
        r.notBackedUp = 0
        reminders.save(r)
    }

    // MARK: Reminders

    /// The backup reminder's switch (DM9: on by default).
    public var remindersEnabled: Bool {
        get { reminders.load().enabled }
        set {
            var r = reminders.load()
            r.enabled = newValue
            reminders.save(r)
            planReminder()
        }
    }

    /// The reminder to schedule now; nil = none. The app schedules it as a local notification,
    /// since iOS gives no reliable background time to decide later. Locking keeps it.
    public private(set) var reminderPlan: ReminderPlan?

    /// The reminder was shown at `date` (seen among the delivered notifications): the next one is
    /// a month later.
    public func reminderShown(at date: Date) {
        var r = reminders.load()
        guard r.lastRemindedAt.map({ $0 < date }) ?? true else { return }
        r.lastRemindedAt = date
        reminders.save(r)
        planReminder()
    }

    private func planReminder() {
        let r = reminders.load()
        let plan = r.next.map { ReminderPlan(date: $0, body: Backup.staleSentence(notBackedUp: r.notBackedUp)) }
        if plan != reminderPlan { reminderPlan = plan }
    }

    /// Whether to offer reminders before the system's notification prompt: once, right after
    /// the first backup is saved, while reminders are on. `granted`: notifications are allowed.
    public func shouldOfferReminders(granted: Bool) -> Bool {
        let r = reminders.load()
        return r.enabled && !granted && !r.askedNotifications
    }

    /// The offer was answered (either way); it isn't made again.
    public func remindersOffered() {
        var r = reminders.load()
        r.askedNotifications = true
        reminders.save(r)
    }

    // MARK: Auto-lock

    /// The app left the screen.
    public func onBackground() {
        if leftAt == nil { leftAt = now() }
        // Coming back is a return: a locked vault prompts by itself again.
        autoUnlockDue = true
    }

    /// The app is back: locks if it was away at least `autoLockAfter`. True if it locked.
    @discardableResult
    public func onForeground() -> Bool {
        guard let left = leftAt else { return false }
        leftAt = nil
        if vault != nil && now().timeIntervalSince(left) >= autoLockAfter {
            lock(afterAway: true)
            return true
        }
        // Still open: the AutoFill extension may have saved meanwhile ([Remember] sets a
        // website), so the rows follow; a vault deleted or replaced meanwhile locks.
        if let v = vault {
            do {
                if try v.reloadIfChanged() { refresh() }
            } catch {
                lock(afterAway: false)
                return true
            }
        }
        return false
    }
}

/// The backup's passphrase was refused (wrong, or the file is damaged: the two can't be told apart).
func isWrongPassphrase(_ error: Error) -> Bool {
    if case .WrongPassphrase? = error as? CoreError { return true }
    return false
}

/// The text to show for an error: the core's own sentences, ours, or the system's.
public func describe(_ error: Error) -> String {
    if error is CoreError, let message = coreMessage(error) { return message }
    return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
}

/// The sentence a core error carries. UniFFI's Swift errors describe themselves as
/// `CoreError.InvalidLink(message: "…")`; every case has one `message`, which is what to show.
func coreMessage(_ error: Error) -> String? {
    guard let payload = Mirror(reflecting: error).children.first?.value else { return nil }
    if let s = payload as? String { return s }
    return Mirror(reflecting: payload).children.first { $0.label == "message" }?.value as? String
}

/// The store and vault cross to background tasks one call at a time, never concurrently: the
/// model's `busy` flag and the main actor serialise them.
private struct SendableStore: @unchecked Sendable { let store: Store; init(_ s: Store) { store = s } }
private struct SendableVault: @unchecked Sendable { let vault: OpenVault; init(_ v: OpenVault) { vault = v } }
