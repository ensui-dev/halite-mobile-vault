package sh.halite.vault

import sh.halite.core.AccountInfo
import sh.halite.core.BackupNeed
import sh.halite.core.CodeInfo
import sh.halite.core.CoreException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext

/** Where the vault is. */
enum class Phase { SETUP, LOCKED, KEY_LOST, UNLOCKED }

/** What the screens show. */
data class UiState(
    val phase: Phase,
    /** A system prompt (or slow work) is under way. */
    val busy: Boolean = false,
    /** The outcome of setup, unlock or restore, shown on those screens. */
    val status: String? = null,
    val accounts: List<AccountInfo> = emptyList(),
    val codes: Map<Long, CodeInfo> = emptyMap(),
    /** In a code's last [NEXT_CODE_SECONDS] seconds, the code that follows it (DM10). */
    val next: Map<Long, CodeInfo> = emptyMap(),
    val query: String = "",
    val backupNeed: BackupNeed = BackupNeed.NONE,
    /** Accounts added since the last backup (the banner's count). */
    val notBackedUp: Int = 0,
    /** Accounts in the vault (the list may be filtered by the search). */
    val accountCount: Int = 0,
    /** The last lock was the 1-minute auto-lock (the lock screen says so). */
    val lockedAfterAway: Boolean = false,
    /**
     * Locked with Lock now: the lock screen waits for [Unlock] rather than prompting (vault.md §2),
     * until [Unlock] is tapped or the person comes back to the app.
     */
    val lockedByHand: Boolean = false,
    /** Accounts just added, shown with a fading highlight (pattern 14) until [AppModel.highlightShown]. */
    val highlighted: Set<Long> = emptySet(),
    /** Setup or restore found no screen lock: the pattern-17 state shows until one is set. */
    val noScreenLock: Boolean = false,
    /** A restore (first run or key lost) just brought this many accounts; said once on Accounts. */
    val restored: Int? = null,
    /**
     * This unlock found the phone's fingerprints or faces changed (DM29): Accounts warns once,
     * until dismissed or the vault locks.
     */
    val enrolmentChanged: Boolean = false,
)

/** How long the app may stay in the background before it locks itself (decision D31). */
const val AUTO_LOCK_AFTER_MS = 60_000L

/** The next code shows in a code's last 5 seconds (DM10). */
const val NEXT_CODE_SECONDS = 5

/**
 * Halite Vault's logic, without any UI: the phases, the system prompt around
 * the Keystore key, and the account operations, on the Rust core. Slow work (the core's
 * Argon2id, file I/O) runs on [io].
 */
class AppModel(
    private val store: Store,
    private val guard: KeyGuard,
    private val prompter: Prompter,
    private val io: CoroutineDispatcher,
    private val now: () -> Long = System::currentTimeMillis,
    private val reminders: ReminderStore = object : ReminderStore {
        private var s = ReminderState()
        override fun load() = s
        override fun save(state: ReminderState) { s = state }
    },
    /** The local debug log (logcat), for the details no screen shows; never sent anywhere. */
    private val log: (String, Throwable) -> Unit = { what, e -> android.util.Log.w("HaliteVault", what, e) },
) {
    private var vault: OpenVault? = null
    private var leftAt: Long? = null

    private val _state = MutableStateFlow(UiState(phase = if (store.exists()) Phase.LOCKED else Phase.SETUP))
    val state: StateFlow<UiState> = _state.asStateFlow()

    private fun refresh() {
        val v = vault ?: return
        val all = v.accounts("")
        val need = v.backupNeed()
        val seconds = now() / 1000
        val codes = v.codes(seconds).associateBy { c -> c.id.toLong() }
        // Codes ending within NEXT_CODE_SECONDS: the next window starts by then and lasts at
        // least 30 s, so the codes at that moment are each one's next code.
        val ending = codes.filterValues { c -> c.secondsLeft.toInt() <= NEXT_CODE_SECONDS }.keys
        val next = if (ending.isEmpty()) emptyMap()
        else v.codes(seconds + NEXT_CODE_SECONDS).filter { c -> c.id.toLong() in ending }.associateBy { c -> c.id.toLong() }
        _state.update {
            it.copy(
                accounts = v.accounts(it.query),
                accountCount = all.size,
                codes = codes,
                next = next,
                backupNeed = need,
            )
        }
        // What the locked-vault reminder check needs (DM9): no names, just whether and how many.
        val r = reminders.load()
        val notBackedUp = all.count { a -> a.id.toLong() !in r.backedUp }
        _state.update { it.copy(notBackedUp = notBackedUp) }
        val changed = need != BackupNeed.NONE
        if (r.changed != changed || r.notBackedUp != notBackedUp) {
            reminders.save(r.copy(changed = changed, notBackedUp = notBackedUp))
        }
    }

    /** When the last backup was saved or restored (ms), or null if there's none yet. */
    val lastBackupAt: Long? get() = reminders.load().lastBackupAt.takeIf { it > 0 }

    /** The backup reminder's switch (DM9: on by default). */
    val remindersEnabled: Boolean get() = reminders.load().enabled

    fun setRemindersEnabled(on: Boolean) {
        reminders.save(reminders.load().copy(enabled = on))
    }

    /**
     * Whether to offer reminders before the system's notification prompt: once, right after the
     * first backup is saved, while reminders are on (vault.md section 9). [granted] is whether the
     * app may already post notifications.
     */
    fun shouldOfferReminders(granted: Boolean): Boolean {
        val r = reminders.load()
        return r.enabled && !granted && !r.askedNotifications
    }

    /** The offer was answered (either way); it isn't made again. */
    fun remindersOffered() {
        reminders.save(reminders.load().copy(askedNotifications = true))
    }

    /** Every account is in a backup now (saved, or restored from one). */
    private fun backedUpNow() {
        val ids = vault?.accounts("")?.map { it.id.toLong() }?.toSet() ?: return
        reminders.save(reminders.load().copy(lastBackupAt = now(), backedUp = ids, changed = false, notBackedUp = 0))
    }

    /** New codes (call every second while the codes are on screen). */
    fun tick() = refresh()

    fun search(query: String) {
        _state.update { it.copy(query = query) }
        refresh()
    }

    private fun opened(v: OpenVault) {
        vault = v
        _state.update { UiState(phase = Phase.UNLOCKED) }
        refresh()
    }

    /**
     * [unexpected]: the sentence for a failure that isn't a cancel, key lost or the core's own
     * sentence (vault.md §2: no system error text is ever shown; the details go to the log).
     */
    private fun failed(e: Throwable, unexpected: String?) {
        val shown = unexpected != null && e !is CoreException && e !is CancelledException &&
            e !is NoScreenLockException && e !is KeyInvalidatedException && e !is NoKeyException
        if (shown) log(if (unexpected == UNLOCK_FAILED) "Unlock failed" else "Setting up the key failed", e)
        _state.update {
            when (e) {
                is CancelledException -> it.copy(busy = false, status = null)
                is NoScreenLockException -> it.copy(busy = false, status = null, noScreenLock = true)
                // The key-lost screen says why in pattern 17's words; nothing carries on to Restore.
                is KeyInvalidatedException, is NoKeyException -> it.copy(busy = false, phase = Phase.KEY_LOST, status = null)
                else -> it.copy(busy = false, status = if (shown) unexpected else e.message ?: e.toString())
            }
        }
    }

    /** A new key wrapped behind the prompt, and the new vault built with it. */
    private suspend fun newVault(title: String, build: (ByteArray, ByteArray) -> OpenVault) {
        when (guard.availability()) {
            Availability.READY -> {}
            Availability.NO_SCREEN_LOCK -> throw NoScreenLockException()
            Availability.UNAVAILABLE -> throw IllegalStateException("No key protected by the screen lock can be made here.")
        }
        guard.createKey()
        val cipher = prompter.authenticate(guard.wrapCipher(), title, "Confirm it's you", screenLockOnly = false)
        val key = store.newDataKey()
        try {
            val wrapped = Wrapped.join(cipher, cipher.doFinal(key))
            opened(withContext(io) { build(key, wrapped) })
        } finally {
            key.fill(0)
        }
    }

    /**
     * Back from the system settings: if a screen lock is set now, the no-screen-lock state
     * goes and the welcome screen is back (vault.md §1).
     */
    fun recheckScreenLock() {
        if (_state.value.noScreenLock && guard.availability() != Availability.NO_SCREEN_LOCK) {
            _state.update { it.copy(noScreenLock = false) }
        }
    }

    /** Setup: a new empty vault. */
    suspend fun setup() = guardedBusy(unexpected = SETUP_FAILED) { newVault("Protect your codes") { k, w -> store.create(k, w) } }

    /**
     * Unlock: the prompt opens the wrapped key, the core opens the vault. After a change of
     * fingerprints or faces (DM29) only the screen lock is offered, and once it has opened the
     * vault, the change counts as seen and Accounts warns once.
     */
    suspend fun unlock() = guardedBusy(unexpected = UNLOCK_FAILED) {
        // Tapped [Unlock] (or came back): from here the lock screen behaves as after any lock.
        _state.update { it.copy(lockedByHand = false) }
        val wrapped = withContext(io) { store.wrappedKey() }
        val changed = guard.enrolmentChanged()
        val cipher = prompter.authenticate(guard.unwrapCipher(wrapped), "Unlock Halite Vault", null, screenLockOnly = changed)
        val out = ByteArray(wrapped.size)
        try {
            val len = Wrapped.open(cipher, wrapped, out)
            val key = out.copyOf(len)
            try {
                opened(withContext(io) { store.open(key) })
            } finally {
                key.fill(0)
            }
        } finally {
            out.fill(0)
        }
        if (changed) {
            guard.renewEnrolmentCheck()
            _state.update { it.copy(enrolmentChanged = true) }
        }
    }

    /** The fingerprints-or-faces warning was closed. */
    fun enrolmentWarningDismissed() = _state.update { it.copy(enrolmentChanged = false) }

    private suspend fun guardedBusy(unexpected: String? = null, f: suspend () -> Unit) {
        if (_state.value.busy) return
        _state.update { it.copy(busy = true, status = null) }
        try {
            f()
            _state.update { it.copy(busy = false) }
        } catch (e: Exception) {
            failed(e, unexpected)
        }
    }

    /**
     * Lock now: the core wipes the key and the accounts; nothing stays on screen. The lock screen
     * waits for [Unlock] (vault.md §2: often to hand the phone over, when a glance would open it).
     */
    fun lock() = lock(afterAway = false, byHand = true)

    private fun lock(afterAway: Boolean, byHand: Boolean = false) {
        vault?.lock()
        vault = null
        _state.value = UiState(
            phase = if (store.exists()) Phase.LOCKED else Phase.SETUP,
            lockedAfterAway = afterAway,
            lockedByHand = byHand,
        )
    }

    /** Deletes the vault and its key (after the person confirmed). */
    suspend fun startOver() {
        // Straight to setup: through the locked state, the lock screen would start an unlock
        // that fails once the vault is gone and leaves its error on the welcome screen.
        vault?.lock()
        vault = null
        _state.value = UiState(phase = Phase.SETUP)
        withContext(io) { store.delete() }
        guard.deleteKey()
        _state.value = UiState(phase = Phase.SETUP)
    }

    /** Adds a pasted link (its bytes are wiped here once added). Returns an error to show, or null. */
    fun addLink(link: ByteArray): String? = try {
        val id = vault?.addLink(link) ?: return "Halite Vault is locked."
        refresh()
        _state.update { it.copy(highlighted = setOf(id)) }
        null
    } catch (e: CoreException) {
        e.message
    } finally {
        link.fill(0)
    }

    /** A camera frame from the scanner; a setup code found is added (and highlighted). */
    fun scanFrame(luma: ByteArray, width: Int, height: Int, rowStride: Int): Result<Scan> = try {
        val v = vault ?: return Result.failure(IllegalStateException("Halite Vault is locked."))
        val scan = v.scanFrame(luma, width, height, rowStride)
        if (scan is Scan.Added) {
            refresh()
            _state.update { it.copy(highlighted = setOf(scan.id)) }
        }
        Result.success(scan)
    } catch (e: CoreException) {
        Result.failure(e)
    }

    fun edit(id: Long, issuer: String, account: String): String? = try {
        vault?.edit(id, issuer, account)
        refresh()
        null
    } catch (e: CoreException) {
        e.message
    }

    /**
     * Sets an account's Website (vault.md §5, DM26): the core shortens a pasted address to the
     * website and refuses what can't be one. Returns the core's sentence to show, or null.
     */
    fun setWebsite(id: Long, website: String): String? = try {
        vault?.setWebsite(id, website.trim())
        refresh()
        null
    } catch (e: CoreException) {
        e.message
    }

    fun remove(id: Long): String? = try {
        vault?.remove(id)
        refresh()
        null
    } catch (e: CoreException) {
        e.message
    }

    /**
     * The required first backup's only way out (DM12): deletes the accounts it would back up
     * (just added, so the service's setup code can add them again). Returns an error, or null.
     */
    fun deleteUnbackedUp(): String? = try {
        val v = vault ?: return "Halite Vault is locked."
        if (v.backupNeed() == BackupNeed.FIRST) v.accounts("").forEach { v.remove(it.id.toLong()) }
        refresh()
        null
    } catch (e: CoreException) {
        e.message
    }

    /** An encrypted backup (Argon2id, on [io]); the passphrase bytes are wiped afterwards. */
    suspend fun backup(passphrase: ByteArray): Result<ByteArray> = try {
        val v = vault ?: return Result.failure(Exception("Halite Vault is locked."))
        Result.success(withContext(io) { v.backup(passphrase) })
    } catch (e: CoreException) {
        Result.failure(e)
    } finally {
        passphrase.fill(0)
    }

    /** The backup file is safely saved. */
    fun backupDone() {
        vault?.backupDone()
        backedUpNow()
        refresh()
    }

    /** Restore, step 1: reads the backup (Argon2id). Returns how many accounts it holds. */
    suspend fun readBackup(file: ByteArray, passphrase: ByteArray): Result<Int> = try {
        Result.success(withContext(io) { store.readBackup(file, passphrase) })
    } catch (e: CoreException) {
        Result.failure(e)
    } finally {
        passphrase.fill(0)
    }

    /**
     * Restore, step 2: a new key behind the prompt and a new vault with the backup's [count]
     * accounts, which Accounts then says ("Restored 3 accounts.").
     */
    suspend fun restore(count: Int) = guardedBusy(unexpected = SETUP_FAILED) {
        vault?.lock()
        vault = null
        newVault("Restore your codes") { k, w -> store.createRestored(k, w) }
        backedUpNow()
        _state.update { it.copy(restored = count) }
    }

    /** "Restored 3 accounts." was shown. */
    fun restoredShown() = _state.update { it.copy(restored = null) }

    /**
     * Restoring from Settings (DM13), after [readBackup]: adds the backup's accounts that
     * aren't here yet (the same setup key is the same account, whatever its names).
     */
    /**
     * Check backup file (vault.md §7a): opens it with [passphrase] and compares it with the
     * accounts here. Nothing on the phone changes, not even the backup reminder. The core's
     * errors come back as they are, for the screen to show as Restore does.
     */
    suspend fun checkBackup(file: ByteArray, passphrase: ByteArray): Result<Checked> {
        try {
            val v = vault ?: return Result.failure(IllegalStateException("Halite Vault is locked."))
            return Result.success(withContext(io) { store.checkBackup(file, passphrase, v) })
        } catch (e: CoreException) {
            return Result.failure(e)
        } finally {
            passphrase.fill(0)
        }
    }

    suspend fun mergeRestored(): Result<Merged> {
        val v = vault ?: return Result.failure(IllegalStateException("Halite Vault is locked."))
        return try {
            val before = v.accounts("").map { it.id.toLong() }.toSet()
            val merged = withContext(io) { store.mergeRestored(v) }
            refresh()
            val added = v.accounts("").map { it.id.toLong() }.toSet() - before
            _state.update { it.copy(highlighted = added) }
            Result.success(merged)
        } catch (e: CoreException) {
            Result.failure(e)
        }
    }

    /** The highlight on just-added accounts has been shown. */
    fun highlightShown() = _state.update { it.copy(highlighted = emptySet()) }

    /** The app left the screen. */
    fun onBackground() {
        if (leftAt == null) leftAt = now()
    }

    /**
     * The app is back: locks if it was away at least [AUTO_LOCK_AFTER_MS]. True if the unlock
     * should prompt now: it just locked, or it was locked with Lock now (from this return on,
     * the prompt is automatic again, pattern 17).
     */
    fun onForeground(): Boolean {
        val left = leftAt ?: return false
        leftAt = null
        if (vault != null && now() - left >= AUTO_LOCK_AFTER_MS) {
            lock(afterAway = true)
            return true
        }
        if (_state.value.phase == Phase.LOCKED && _state.value.lockedByHand) {
            _state.update { it.copy(lockedByHand = false) }
            return true
        }
        return false
    }

    companion object {
        /**
         * Unlocking failed for any reason but a cancel, key lost or the core's sentence: the
         * prompt's errors (failed, lockout) or the Keystore decrypting nothing (vault.md §2).
         */
        const val UNLOCK_FAILED = "Halite Vault couldn't unlock. Try again, and if it keeps failing, restart your phone."

        /**
         * Setting up the key failed (setup, or a restore making its new key) for any reason but a
         * cancel or no screen lock: the prompt's errors, the Keystore, no protected key (vault.md §1).
         */
        const val SETUP_FAILED = "Halite Vault couldn't set up its key on this phone. Try again, and if it keeps failing, restart your phone."
    }
}
