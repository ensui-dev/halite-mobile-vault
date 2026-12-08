package sh.halite.vault

import sh.halite.core.AccountInfo
import sh.halite.core.BackupNeed
import sh.halite.core.CodeInfo
import sh.halite.core.CoreException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The model's logic with fakes: a software key for the Keystore, an in-memory vault. */
class AppModelTest {
    private class FakeGuard : KeyGuard {
        var key: SecretKey? = null
        var invalidated = false
        var availability = Availability.READY
        /** Fingerprints or faces changed since the last check (the canary, on a phone). */
        var enrolmentChange = false
        override fun enrolmentChanged() = enrolmentChange
        override fun renewEnrolmentCheck() {
            enrolmentChange = false
        }
        override fun availability() = availability
        override fun keyExists() = key != null
        override fun createKey() {
            key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        }
        override fun deleteKey() {
            key = null
        }
        override fun wrapCipher(): Cipher {
            if (invalidated) throw KeyInvalidatedException()
            return Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key ?: throw NoKeyException()) }
        }
        override fun unwrapCipher(wrapped: ByteArray): Cipher {
            if (invalidated) throw KeyInvalidatedException()
            return Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key ?: throw NoKeyException(), GCMParameterSpec(128, wrapped, 0, 12))
            }
        }
    }

    private class FakeVault(val key: ByteArray) : OpenVault {
        val items = mutableListOf<AccountInfo>()
        var pending = false
        var made = false
        var locked = false
        override fun accounts(query: String) = items.filter { it.title.contains(query, ignoreCase = true) }
        // A new code every 30 s: the window number, so a test can tell this code from the next.
        override fun codes(unixTime: Long) = items.map {
            val w = "%06d".format(unixTime / 30 % 1_000_000)
            CodeInfo(it.id, "${w.take(3)} ${w.drop(3)}", w, (30 - unixTime % 30).toUInt(), period = 30u)
        }
        override fun addLink(link: ByteArray): Long {
            val text = String(link)
            require(text.startsWith("otpauth://")) { "not a link" }
            val id = items.size.toLong() + 1
            items += AccountInfo(id.toULong(), "GitHub", "me", "GitHub", website = "", websiteDisplay = "")
            pending = true
            return id
        }
        override fun scanFrame(luma: ByteArray, width: Int, height: Int, rowStride: Int): Scan = Scan.Nothing
        override fun edit(id: Long, issuer: String, account: String) {}
        override fun setWebsite(id: Long, website: String) {
            if (website.contains(' ')) throw CoreException.InvalidEdit("Enter a website like github.com.")
            val i = items.indexOfFirst { it.id.toLong() == id }
            items[i] = items[i].copy(website = website, websiteDisplay = website)
        }
        override fun remove(id: Long) {
            items.removeAll { it.id.toLong() == id }
        }
        override fun backupNeed() = when {
            !pending || items.isEmpty() -> BackupNeed.NONE
            !made -> BackupNeed.FIRST
            else -> BackupNeed.STALE
        }
        override fun backup(passphrase: ByteArray) = "backup".toByteArray()
        override fun backupDone() {
            pending = false
            made = true
        }
        override fun lock() {
            locked = true
        }
    }

    private class FakeStore : Store {
        var wrapped: ByteArray? = null
        var key: ByteArray? = null
        var vault: FakeVault? = null
        override fun exists() = wrapped != null
        override fun wrappedKey() = wrapped ?: error("no vault")
        override fun newDataKey() = ByteArray(32) { it.toByte() }
        override fun create(dataKey: ByteArray, wrappedKey: ByteArray): OpenVault {
            wrapped = wrappedKey
            key = dataKey.copyOf()
            return FakeVault(dataKey.copyOf()).also { vault = it }
        }
        override fun open(dataKey: ByteArray): OpenVault {
            require(dataKey.contentEquals(key)) { "wrong key" }
            return vault!!.also { it.locked = false }
        }
        override fun readBackup(file: ByteArray, passphrase: ByteArray) = 1
        override fun createRestored(dataKey: ByteArray, wrappedKey: ByteArray) = create(dataKey, wrappedKey)
        var mergeResult = Merged(added = 2, alreadyHere = 1)
        override fun mergeRestored(into: OpenVault): Merged {
            val v = into as FakeVault
            repeat(mergeResult.added) { v.addLink("otpauth://totp/Merged$it:me?secret=JBSWY3DPEHPK3PXP".toByteArray()) }
            return mergeResult
        }
        var checkedPassphrase: String? = null
        override fun checkBackup(file: ByteArray, passphrase: ByteArray, against: OpenVault): Checked {
            checkedPassphrase = String(passphrase)
            if (checkedPassphrase == "wrong") throw CoreException.WrongPassphrase("That passphrase doesn't open this backup.")
            return Checked(inBackup = 2, onPhone = against.accounts("").size, missing = 1)
        }

        /** Called as the vault is deleted, to look at the model's state then. */
        var onDelete: () -> Unit = {}
        override fun delete() {
            onDelete()
            wrapped = null
            vault = null
        }
    }

    /** The prompt, as if the person confirmed at once. */
    private val confirm = Prompter { cipher, _, _, _ -> cipher }

    private class FakeReminders : ReminderStore {
        var s = ReminderState()
        override fun load() = s
        override fun save(state: ReminderState) { s = state }
    }

    private fun model(
        store: FakeStore,
        guard: FakeGuard,
        reminders: ReminderStore = FakeReminders(),
        clock: () -> Long = { 1_000_000L },
        prompter: Prompter = confirm,
        log: (String, Throwable) -> Unit = { _, _ -> },
    ) = AppModel(store, guard, prompter, Dispatchers.Unconfined, clock, reminders, log)

    @Test fun checkingABackupChangesNothingAndWipesThePassphrase() = runTest {
        val store = FakeStore()
        val reminders = FakeReminders()
        val m = model(store, FakeGuard(), reminders)
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        val before = reminders.s
        val pass = "correct horse".toByteArray()
        val r = m.checkBackup("file".toByteArray(), pass).getOrThrow()
        assertEquals(Checked(inBackup = 2, onPhone = 1, missing = 1), r)
        assertEquals("correct horse", store.checkedPassphrase)
        assertTrue("the passphrase is wiped", pass.all { it == 0.toByte() })
        assertEquals("the reminder doesn't count it as a backup", before, reminders.s)
        // The core's error, by kind, for the damaged-copy hint as on Restore.
        assertTrue(m.checkBackup("file".toByteArray(), "wrong".toByteArray()).exceptionOrNull() is CoreException.WrongPassphrase)
    }

    @Test fun checkedSaysWhatTheBackupLacks() {
        assertEquals("This backup opens with that passphrase.", Checked(12, 12, 0).title)
        assertEquals("It has all 12 accounts on this phone.", Checked(12, 12, 0).detail)
        assertEquals("It has the account on this phone.", Checked(3, 1, 0).detail)
        assertEquals("3 accounts on this phone aren't in it.", Checked(9, 12, 3).detail)
        assertEquals("1 account on this phone isn't in it.", Checked(11, 12, 1).detail)
        assertEquals("It has 12 accounts. There are none on this phone to compare with.", Checked(12, 0, 0).detail)
        assertEquals("It has 1 account. There are none on this phone to compare with.", Checked(1, 0, 0).detail)
        assertEquals("This backup has no accounts.", Checked(0, 0, 0).detail)
        assertEquals("This backup has no accounts. The 12 accounts on this phone aren't in it.", Checked(0, 12, 12).detail)
        assertEquals("This backup has no accounts. The account on this phone isn't in it.", Checked(0, 1, 1).detail)
    }

    @Test fun startingOverGoesStraightToSetup() = runTest {
        val store = FakeStore()
        val m = model(store, FakeGuard())
        m.setup()
        // While the vault is deleted the lock screen mustn't show: it would start an unlock.
        var phaseThen: Phase? = null
        store.onDelete = { phaseThen = m.state.value.phase }
        m.startOver()
        assertEquals(Phase.SETUP, phaseThen)
        assertEquals(Phase.SETUP, m.state.value.phase)
        assertNull(m.state.value.status)
    }

    @Test fun changedFingerprintsKeepTheKeyUseTheScreenLockAndWarnOnce() = runTest {
        val store = FakeStore()
        val guard = FakeGuard()
        val screenLockOnly = mutableListOf<Boolean>()
        val m = model(store, guard, prompter = { cipher, _, _, only -> screenLockOnly += only; cipher })
        m.setup()
        m.lock()
        guard.enrolmentChange = true
        m.unlock()
        assertEquals("DM29: the key still opens the vault", Phase.UNLOCKED, m.state.value.phase)
        assertEquals("only the screen lock is offered", true, screenLockOnly.last())
        assertTrue("Accounts warns", m.state.value.enrolmentChanged)
        assertFalse("the change counts as seen", guard.enrolmentChange)
        m.enrolmentWarningDismissed()
        assertFalse(m.state.value.enrolmentChanged)
        m.lock()
        m.unlock()
        assertEquals("fingerprints and faces again", false, screenLockOnly.last())
        assertFalse("the warning was once", m.state.value.enrolmentChanged)
    }

    @Test fun theWarningGoesWithTheLockAndACancelledUnlockKeepsTheChange() = runTest {
        val store = FakeStore()
        val guard = FakeGuard()
        var cancel = false
        val m = model(store, guard, prompter = { cipher, _, _, _ -> if (cancel) throw CancelledException() else cipher })
        m.setup()
        m.lock()
        guard.enrolmentChange = true
        cancel = true
        m.unlock()
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertTrue("still to be dealt with", guard.enrolmentChange)
        cancel = false
        m.unlock()
        assertTrue(m.state.value.enrolmentChanged)
        // Not closed: gone after that open (vault.md §2).
        m.lock()
        m.unlock()
        assertFalse(m.state.value.enrolmentChanged)
    }

    @Test fun anUnlockThatFailsSaysVaultsSentenceNeverTheSystemsText() = runTest {
        // vault.md §2: the prompt failing (here a lockout) or the Keystore decrypting nothing.
        val store = FakeStore()
        val guard = FakeGuard()
        var fail: Exception? = null
        val logged = mutableListOf<Throwable>()
        val m = model(store, guard, prompter = { cipher, _, _, _ -> fail?.let { throw it } ?: cipher }, log = { _, e -> logged += e })
        m.setup()
        m.lock()

        fail = PromptFailedException(7, "Too many attempts. Try again later.")
        m.unlock()
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertEquals(AppModel.UNLOCK_FAILED, m.state.value.status)
        assertEquals("the details go to the log", listOf<Throwable>(fail!!), logged)

        // Unlock again: the line goes as the prompt opens; a cancel then says nothing.
        fail = CancelledException()
        m.unlock()
        assertNull(m.state.value.status)
        assertEquals(1, logged.size)

        // The key there but not the one that wrapped the vault's: the decrypt fails.
        fail = null
        guard.createKey()
        m.unlock()
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertEquals(AppModel.UNLOCK_FAILED, m.state.value.status)
        assertTrue(logged.last() is javax.crypto.AEADBadTagException)
    }

    @Test fun setupUnlockAndLock() = runTest {
        val store = FakeStore()
        val guard = FakeGuard()
        val m = model(store, guard)
        assertEquals(Phase.SETUP, m.state.value.phase)

        m.setup()
        assertEquals(Phase.UNLOCKED, m.state.value.phase)
        assertTrue("the data key went in wrapped, not in the clear", !store.wrapped!!.contentEquals(store.key))

        val link = "otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray()
        assertNull(m.addLink(link))
        assertTrue("the link's bytes are wiped", link.all { it == 0.toByte() })
        assertEquals(BackupNeed.FIRST, m.state.value.backupNeed)

        m.lock()
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertTrue(m.state.value.accounts.isEmpty())
        assertTrue(store.vault!!.locked)

        m.unlock()
        assertEquals(Phase.UNLOCKED, m.state.value.phase)
        assertEquals(1, m.state.value.accountCount)
    }

    @Test fun aWebsiteIsSetOrItsSentenceReturned() = runTest {
        val m = model(FakeStore(), FakeGuard())
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertNull(m.setWebsite(1, " github.com "))
        assertEquals("github.com", m.state.value.accounts.single().websiteDisplay)
        // The core's sentence, as written.
        assertEquals("Enter a website like github.com.", m.setWebsite(1, "not a site"))
        assertEquals("github.com", m.state.value.accounts.single().websiteDisplay)
    }

    @Test fun anInvalidatedKeyLeadsToRestore() = runTest {
        val store = FakeStore()
        val guard = FakeGuard()
        val m = model(store, guard)
        m.setup()
        m.lock()
        guard.invalidated = true
        m.unlock()
        assertEquals(Phase.KEY_LOST, m.state.value.phase)
        guard.invalidated = false

        assertEquals(1, m.readBackup("file".toByteArray(), "pass".toByteArray()).getOrThrow())
        m.restore(1)
        assertEquals(Phase.UNLOCKED, m.state.value.phase)
        assertEquals("Accounts says how many came back", 1, m.state.value.restored)
        m.restoredShown()
        assertNull(m.state.value.restored)
    }

    @Test fun cancellingAndNoScreenLockAreReported() = runTest {
        val store = FakeStore()
        val guard = FakeGuard().apply { availability = Availability.NO_SCREEN_LOCK }
        val m = model(store, guard)
        m.setup()
        assertEquals(Phase.SETUP, m.state.value.phase)
        // The pattern-17 screen, not an error line.
        assertTrue(m.state.value.noScreenLock)
        assertNull(m.state.value.status)
        assertFalse(m.state.value.busy)
        m.recheckScreenLock()
        assertTrue("still no lock: the state stays", m.state.value.noScreenLock)

        guard.availability = Availability.READY
        m.recheckScreenLock()
        assertFalse("a lock was set: back to the welcome screen", m.state.value.noScreenLock)
        val cancelling = AppModel(store, guard, { _, _, _, _ -> throw CancelledException() }, Dispatchers.Unconfined)
        cancelling.setup()
        assertEquals(Phase.SETUP, cancelling.state.value.phase)
        assertNull("a cancelled prompt says nothing", cancelling.state.value.status)
    }

    @Test fun autoLockAfterAMinuteAway() = runTest {
        var t = 0L
        val m = model(FakeStore(), FakeGuard(), clock = { t })
        m.setup()
        m.onBackground()
        t += 3_000
        assertFalse("a short absence (the prompt, the file picker) doesn't lock", m.onForeground())
        assertEquals(Phase.UNLOCKED, m.state.value.phase)

        m.onBackground()
        t += AUTO_LOCK_AFTER_MS
        assertTrue(m.onForeground())
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertTrue("the lock screen says why", m.state.value.lockedAfterAway)
    }

    @Test fun lockNowWaitsForUnlockUntilTheNextReturn() = runTest {
        // vault.md §2: Lock now doesn't prompt; tapping Unlock or coming back to the app does.
        var t = 0L
        val m = model(FakeStore(), FakeGuard(), clock = { t })
        m.setup()
        m.lock()
        assertEquals(Phase.LOCKED, m.state.value.phase)
        assertTrue(m.state.value.lockedByHand)
        m.onBackground()
        t += 3_000
        assertTrue("back in the app: prompt now", m.onForeground())
        assertFalse(m.state.value.lockedByHand)
        m.onBackground()
        t += 3_000
        assertFalse("then as after any lock: not again", m.onForeground())

        m.unlock()
        m.lock()
        m.unlock()
        assertEquals(Phase.UNLOCKED, m.state.value.phase)
        assertFalse(m.state.value.lockedByHand)
        m.onBackground()
        t += AUTO_LOCK_AFTER_MS
        assertTrue(m.onForeground())
        assertFalse("the auto-lock prompts as before", m.state.value.lockedByHand)
    }

    @Test fun aSetupThatFailsSaysTheKeyLineNeverTheSystemsText() = runTest {
        // vault.md §1: every failure but a cancel or no screen lock.
        val guard = FakeGuard()
        val logged = mutableListOf<Throwable>()
        var fail: Exception? = PromptFailedException(7, "Too many attempts. Try again later.")
        val m = model(FakeStore(), guard, prompter = { cipher, _, _, _ -> fail?.let { throw it } ?: cipher }, log = { _, e -> logged += e })
        m.setup()
        assertEquals(Phase.SETUP, m.state.value.phase)
        assertEquals(AppModel.SETUP_FAILED, m.state.value.status)
        assertEquals(1, logged.size)

        fail = null
        guard.availability = Availability.UNAVAILABLE
        m.setup()
        assertEquals(AppModel.SETUP_FAILED, m.state.value.status)

        guard.availability = Availability.NO_SCREEN_LOCK
        m.setup()
        assertNull(m.state.value.status)
        assertTrue(m.state.value.noScreenLock)
        assertEquals("no screen lock isn't a failure to log", 2, logged.size)

        guard.availability = Availability.READY
        fail = CancelledException()
        m.setup()
        assertNull("a cancel says nothing", m.state.value.status)
    }

    @Test fun theReminderStateFollowsBackups() = runTest {
        var t = 5_000_000L
        val reminders = FakeReminders()
        val store = FakeStore()
        val m = AppModel(store, FakeGuard(), confirm, Dispatchers.Unconfined, { t }, reminders)
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertTrue(reminders.s.changed)
        assertEquals(1, reminders.s.notBackedUp)

        m.backupDone()
        assertEquals(t, reminders.s.lastBackupAt)
        assertEquals(0, reminders.s.notBackedUp)
        assertTrue(!reminders.s.changed)

        t += 1_000
        m.addLink("otpauth://totp/Forge:ops?secret=KRSXG5CTMVRXEZLU".toByteArray())
        assertEquals("only the new account counts", 1, reminders.s.notBackedUp)
        assertEquals("the banner's count", 1, m.state.value.notBackedUp)
        assertTrue(reminders.s.changed)

        m.setRemindersEnabled(false)
        assertTrue(!m.remindersEnabled)
    }

    @Test fun remindersAreOfferedOnceAndOnlyWhenNeeded() = runTest {
        val reminders = FakeReminders()
        val m = model(FakeStore(), FakeGuard(), reminders = reminders)
        assertTrue("on by default, not yet allowed: offered", m.shouldOfferReminders(granted = false))
        assertTrue("already allowed: nothing to ask", !m.shouldOfferReminders(granted = true))
        m.remindersOffered()
        assertTrue("asked once, whatever the answer", !m.shouldOfferReminders(granted = false))

        val off = model(FakeStore(), FakeGuard(), reminders = FakeReminders().also { it.s = it.s.copy(enabled = false) })
        assertTrue("reminders turned off: not offered", !off.shouldOfferReminders(granted = false))
    }

    @Test fun theNextCodeShowsInTheLastFiveSeconds() = runTest {
        var t = 30_000L * 1000 // the start of a 30 s window, in ms
        val m = model(FakeStore(), FakeGuard(), clock = { t })
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertTrue("not yet", m.state.value.next.isEmpty())

        t += 25_000 // 5 s left
        m.tick()
        val now = m.state.value.codes.values.single()
        val next = m.state.value.next.values.single()
        assertEquals(5u, now.secondsLeft)
        assertEquals("the code the next window brings", "%06d".format((t / 1000 + 5) / 30 % 1_000_000), next.digits)
        assertTrue(now.digits != next.digits)

        t += 5_000 // the new window: the next code is now the code
        m.tick()
        assertEquals(next.digits, m.state.value.codes.values.single().digits)
        assertTrue(m.state.value.next.isEmpty())
    }

    @Test fun theFirstBackupsWayOutDeletesTheAccount() = runTest {
        val m = model(FakeStore(), FakeGuard())
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertEquals(BackupNeed.FIRST, m.state.value.backupNeed)

        assertNull(m.deleteUnbackedUp())
        assertEquals(0, m.state.value.accountCount)
        assertEquals("nothing to back up any more", BackupNeed.NONE, m.state.value.backupNeed)
    }

    @Test fun theWayOutDoesNothingOnceThereIsABackup() = runTest {
        val m = model(FakeStore(), FakeGuard())
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        m.backupDone()
        m.addLink("otpauth://totp/GitLab:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertEquals(BackupNeed.STALE, m.state.value.backupNeed)
        assertNull(m.deleteUnbackedUp())
        assertEquals("only the required first backup has this way out", 2, m.state.value.accountCount)
    }

    @Test fun restoringFromSettingsAddsWhatIsNew() = runTest {
        val store = FakeStore()
        val m = model(store, FakeGuard())
        m.setup()
        m.addLink("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP".toByteArray())
        assertEquals(1, m.readBackup("file".toByteArray(), "passphrase".toByteArray()).getOrThrow())
        val merged = m.mergeRestored().getOrThrow()
        assertEquals("Added 2 accounts. 1 was already here.", merged.sentence())
        assertEquals("the list shows the new accounts", 3, m.state.value.accountCount)
        assertEquals("the new ones are highlighted on Accounts", setOf(2L, 3L), m.state.value.highlighted)
        m.highlightShown()
        assertTrue(m.state.value.highlighted.isEmpty())
        assertEquals(Phase.UNLOCKED, m.state.value.phase)
    }

    @Test fun backupOutcomes() {
        assertEquals("Backup saved", BackupOutcome.Saved("halite-backup-2026-12-02.halb", 3).title)
        assertEquals("halite-backup-2026-12-02.halb, 3 accounts.", BackupOutcome.Saved("halite-backup-2026-12-02.halb", 3).detail)
        assertEquals("b.halb, 1 account.", BackupOutcome.Saved("b.halb", 1).detail)
        assertEquals("Check it arrived where you sent it: Halite Vault can't tell.", BackupOutcome.Shared.detail)
    }

    @Test fun mergeSentences() {
        assertEquals("Added 1 account.", Merged(1, 0).sentence())
        assertEquals("Added 3 accounts. 2 were already here.", Merged(3, 2).sentence())
        assertEquals("That account was already here.", Merged(0, 1).sentence())
        assertEquals("All 4 accounts were already here.", Merged(0, 4).sentence())
        assertEquals("an empty backup (made before any account)", "This backup has no accounts.", Merged(0, 0).sentence())
    }
}
